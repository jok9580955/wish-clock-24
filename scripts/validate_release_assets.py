#!/usr/bin/env python3
import argparse
import json
from pathlib import Path
from urllib.parse import urlparse

EXPECTED_LOCALE_COUNT = 39
EXPECTED_LOCALES = [
    "ar-SA",
    "ca",
    "cs",
    "da",
    "de-DE",
    "el",
    "en-AU",
    "en-CA",
    "en-GB",
    "en-US",
    "es-ES",
    "es-MX",
    "fi",
    "fr-CA",
    "fr-FR",
    "he",
    "hi",
    "hr",
    "hu",
    "id",
    "it",
    "ja",
    "ko",
    "ms",
    "nl-NL",
    "no",
    "pl",
    "pt-BR",
    "pt-PT",
    "ro",
    "ru",
    "sk",
    "sv",
    "th",
    "tr",
    "uk",
    "vi",
    "zh-Hans",
    "zh-Hant",
]
METADATA_REQUIRED = [
    "name.txt",
    "subtitle.txt",
    "description.txt",
    "keywords.txt",
    "promotional_text.txt",
]
URL_REQUIRED = ["privacy_url.txt", "support_url.txt"]


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8").strip()


def valid_public_url(value: str) -> bool:
    parsed = urlparse(value)
    if parsed.scheme not in {"https", "http"} or not parsed.netloc:
        return False
    return "example." not in parsed.netloc


def check_metadata(root: Path) -> list[str]:
    errors: list[str] = []
    locales = sorted(p for p in root.iterdir() if p.is_dir()) if root.exists() else []
    if len(locales) != EXPECTED_LOCALE_COUNT:
        errors.append(f"metadata locale count is {len(locales)}, expected {EXPECTED_LOCALE_COUNT}")
    locale_names = sorted(p.name for p in locales)
    if locale_names != EXPECTED_LOCALES:
        errors.append(f"metadata locales differ from expected: {locale_names}")

    for locale in locales:
        for filename in METADATA_REQUIRED:
            file_path = locale / filename
            if not file_path.exists():
                errors.append(f"missing {file_path}")
                continue
            value = read_text(file_path)
            if not value:
                errors.append(f"empty {file_path}")
            if filename == "name.txt" and len(value) > 30:
                errors.append(f"name too long in {file_path}: {len(value)}")
            if filename == "subtitle.txt" and len(value) > 30:
                errors.append(f"subtitle too long in {file_path}: {len(value)}")
            if filename == "keywords.txt" and len(value) > 100:
                errors.append(f"keywords too long in {file_path}: {len(value)}")
            if filename == "promotional_text.txt" and len(value) > 170:
                errors.append(f"promotional text too long in {file_path}: {len(value)}")

        for filename in URL_REQUIRED:
            file_path = locale / filename
            if not file_path.exists():
                errors.append(f"missing {file_path}")
                continue
            value = read_text(file_path)
            if not valid_public_url(value):
                errors.append(f"invalid or placeholder URL in {file_path}: {value}")

    return errors


def check_xcstrings(paths: list[Path]) -> list[str]:
    errors: list[str] = []
    for path in paths:
        catalog = json.loads(path.read_text(encoding="utf-8"))
        for key, entry in catalog.get("strings", {}).items():
            localizations = entry.get("localizations", {})
            if len(localizations) != EXPECTED_LOCALE_COUNT:
                errors.append(f"{path} key {key!r} has {len(localizations)} locales")
            locale_names = sorted(localizations)
            if locale_names != EXPECTED_LOCALES:
                errors.append(f"{path} key {key!r} locales differ from expected: {locale_names}")
            for locale, payload in localizations.items():
                unit = payload.get("stringUnit", {})
                if not unit.get("value"):
                    errors.append(f"{path} key {key!r} locale {locale} is empty")
                if unit.get("state") != "translated":
                    errors.append(f"{path} key {key!r} locale {locale} state is {unit.get('state')}")
    return errors


def check_screenshots(root: Path) -> list[str]:
    errors: list[str] = []
    if not root.exists():
        return [f"missing {root}"]
    locales = sorted(p for p in root.iterdir() if p.is_dir())
    if len(locales) != EXPECTED_LOCALE_COUNT:
        errors.append(f"screenshot locale count is {len(locales)}, expected {EXPECTED_LOCALE_COUNT}")
    locale_names = sorted(p.name for p in locales)
    if locale_names != EXPECTED_LOCALES:
        errors.append(f"screenshot locales differ from expected: {locale_names}")
    for locale in locales:
        pngs = list(locale.glob("*.png"))
        iphone = [p for p in pngs if p.name.startswith("iPhone_")]
        ipad = [p for p in pngs if p.name.startswith("iPad_")]
        if len(pngs) != 10 or len(iphone) != 5 or len(ipad) != 5:
            errors.append(f"{locale.name}: total={len(pngs)} iPhone={len(iphone)} iPad={len(ipad)}")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--require-screenshots", action="store_true")
    args = parser.parse_args()

    errors: list[str] = []
    errors.extend(check_metadata(Path("fastlane/metadata")))
    errors.extend(
        check_xcstrings(
            [
                Path("愿望时钟-遇见24小时后的自己/Localizable.xcstrings"),
                Path("愿望时钟-遇见24小时后的自己/InfoPlist.xcstrings"),
            ]
        )
    )
    if args.require_screenshots:
        errors.extend(check_screenshots(Path("fastlane/screenshots")))

    if errors:
        print("Release asset validation failed:")
        for error in errors[:120]:
            print(f"- {error}")
        remaining = len(errors) - 120
        if remaining > 0:
            print(f"... and {remaining} more")
        return 1

    print("Release asset validation passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
