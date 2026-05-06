#!/usr/bin/env ruby
# frozen_string_literal: true

require "digest/md5"
require "deliver"
require "fastlane_core"
require "spaceship"

$stdout.sync = true
$stderr.sync = true
ENV["SPACESHIP_SCREENSHOT_UPLOAD_TIMEOUT"] ||= "2"

APP_IDENTIFIER = "daniaogewoddaniao--ji333.-------24------"
DEFAULT_KEY_ID = "JD5G4LG5XN"
DEFAULT_ISSUER_ID = "f68594d0-23a9-480d-8f1d-6c84b40bf664"
DEFAULT_KEY_PATH = File.expand_path("~/Desktop/AuthKey_#{DEFAULT_KEY_ID}.p8")
SCREENSHOT_ROOT = File.expand_path("../fastlane/screenshots", __dir__)
EXPECTED_TOTAL = 10
EXPECTED_BY_DISPLAY = {
  "APP_IPHONE_67" => 5,
  "APP_IPAD_PRO_3GEN_129" => 5
}.freeze

UploadJob = Struct.new(:locale, :display_type, :set, :path, keyword_init: true)

def retrying(label, tries: 5)
  attempt = 0

  begin
    attempt += 1
    yield
  rescue StandardError => e
    raise if attempt >= tries

    warn "#{label} failed (#{e.class}: #{e.message}); retry #{attempt}/#{tries - 1}"
    sleep(5 * attempt)
    retry
  end
end

def screenshot_paths(locale)
  Dir.glob(File.join(SCREENSHOT_ROOT, locale, "*.png")).sort
end

def local_screenshots(locale)
  screenshot_paths(locale).map { |path| Deliver::AppScreenshot.new(path, locale) }.reject { |screenshot| screenshot.display_type.nil? }
end

def screenshot_counts(localization)
  retrying("fetch screenshot sets for #{localization.locale}") do
    localization.get_app_screenshot_sets.each_with_object({}) do |set, counts|
      counts[set.screenshot_display_type] = set.app_screenshots.count
    end
  end
end

def total_count(localization)
  screenshot_counts(localization).values.sum
end

def complete?(localization)
  counts = screenshot_counts(localization)
  EXPECTED_BY_DISPLAY.all? { |display_type, expected| counts[display_type] == expected } &&
    counts.values.sum == EXPECTED_TOTAL
end

def delete_existing_sets(localization)
  sets = retrying("fetch existing sets for #{localization.locale}") { localization.get_app_screenshot_sets }
  return if sets.empty?

  sets.each do |set|
    retrying("delete #{localization.locale} #{set.screenshot_display_type}", tries: 4) { set.delete! }
    puts "deleted #{localization.locale} #{set.screenshot_display_type}"
  end

  30.times do
    break if total_count(localization).zero?

    sleep(2)
  end
end

def find_or_create_set(localization, display_type)
  sets = retrying("fetch sets for #{localization.locale}") { localization.get_app_screenshot_sets }
  set = sets.find { |item| item.screenshot_display_type == display_type }
  return set if set

  retrying("create #{localization.locale} #{display_type}", tries: 5) do
    begin
      localization.create_app_screenshot_set(attributes: { screenshotDisplayType: display_type })
    rescue StandardError => e
      raise unless e.message.include?("Screenshot Set Already Exists")

      sleep(5)
      localization.get_app_screenshot_sets.find { |item| item.screenshot_display_type == display_type } || raise(e)
    end
  end
end

def wait_until_complete(localization, timeout_seconds: ENV.fetch("DIRECT_SCREENSHOT_VERIFY_TIMEOUT", "240").to_i)
  started_at = Time.now

  loop do
    counts = screenshot_counts(localization)
    total = counts.values.sum
    puts "#{localization.locale}: remote=#{total} #{counts}"
    return true if complete?(localization)
    return false if Time.now - started_at > timeout_seconds

    sleep(10)
  end
end

locales = ARGV.flat_map { |arg| arg.split(",") }.map(&:strip).reject(&:empty?)
abort "Usage: ruby scripts/upload_screenshots_direct.rb locale[,locale...]" if locales.empty?
abort "Missing screenshots directory: #{SCREENSHOT_ROOT}" unless Dir.exist?(SCREENSHOT_ROOT)

key_id = ENV.fetch("APP_STORE_CONNECT_API_KEY_ID", DEFAULT_KEY_ID)
issuer_id = ENV.fetch("APP_STORE_CONNECT_API_KEY_ISSUER_ID", DEFAULT_ISSUER_ID)
key_path = ENV.fetch("APP_STORE_CONNECT_API_KEY_KEYFILEPATH", DEFAULT_KEY_PATH)
abort "Missing App Store Connect API key file: #{key_path}" unless File.exist?(key_path)

Spaceship::ConnectAPI.token = Spaceship::ConnectAPI::Token.create(
  key_id: key_id,
  issuer_id: issuer_id,
  filepath: key_path,
  duration: 1200,
  in_house: false
)

app = retrying("find app") { Spaceship::ConnectAPI::App.find(APP_IDENTIFIER) }
version = retrying("find editable iOS version") { app.get_edit_app_store_version(platform: Spaceship::ConnectAPI::Platform::IOS) }
abort "Could not find editable iOS version for #{APP_IDENTIFIER}" unless version

localizations = retrying("fetch localizations") { version.get_app_store_version_localizations }
failures = []

locales.each do |locale|
  screenshots = local_screenshots(locale)
  grouped = screenshots.group_by(&:display_type)
  expected_present = EXPECTED_BY_DISPLAY.all? { |display_type, expected| grouped[display_type]&.count == expected }
  unless screenshots.count == EXPECTED_TOTAL && expected_present
    failures << "#{locale}: expected 5 iPhone and 5 iPad screenshots, found #{screenshots.count}"
    next
  end

  localization = localizations.find { |item| item.locale == locale }
  unless localization
    retrying("create localization #{locale}") do
      version.create_app_store_version_localization(attributes: { locale: locale })
    end
    localizations = retrying("refresh localizations") { version.get_app_store_version_localizations }
    localization = localizations.find { |item| item.locale == locale }
  end
  unless localization
    failures << "#{locale}: missing App Store localization"
    next
  end

  if complete?(localization)
    puts "#{locale}: already complete"
    next
  end

  delete_existing_sets(localization)

  jobs = []
  grouped.each do |display_type, display_screenshots|
    set = find_or_create_set(localization, display_type)
    display_screenshots.each do |screenshot|
      jobs << UploadJob.new(locale: locale, display_type: display_type, set: set, path: screenshot.path)
    end
  end

  errors = Queue.new
  worker = FastlaneCore::QueueWorker.new(ENV.fetch("DIRECT_SCREENSHOT_THREADS", "3").to_i) do |job|
    retrying("upload #{job.locale} #{File.basename(job.path)}", tries: 4) do
      job.set.upload_screenshot(path: job.path, wait_for_processing: false)
    end
    puts "uploaded #{job.locale} #{job.display_type} #{File.basename(job.path)}"
  rescue StandardError => e
    errors << "#{job.locale} #{File.basename(job.path)}: #{e.class}: #{e.message}"
  end
  worker.batch_enqueue(jobs)
  worker.start

  unless errors.empty?
    failures.concat(errors.size.times.map { errors.pop })
    next
  end

  failures << "#{locale}: remote screenshot verification timed out" unless wait_until_complete(localization)
end

abort "Screenshot upload failed:\n#{failures.join("\n")}" unless failures.empty?

puts "Screenshot upload complete for #{locales.join(', ')}"
