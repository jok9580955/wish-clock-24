#!/usr/bin/env python3
import argparse
import re
import shutil
import subprocess
import time
from pathlib import Path

PROJECT = "愿望时钟-遇见24小时后的自己.xcodeproj"
SCHEME = "愿望时钟-遇见24小时后的自己"
BUNDLE_ID = "daniaogewoddaniao--ji333.-------24------"
SCREEN_MODES = [
    (0, "current"),
    (1, "archive"),
    (2, "personality"),
    (3, "settings"),
    (0, "countdown"),
]


def run(command: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    print("+", " ".join(command))
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if check and result.returncode != 0:
        if result.stdout:
            print(result.stdout)
        raise subprocess.CalledProcessError(result.returncode, command, output=result.stdout)
    return result


def screenshot_with_retry(device_udid: str, target: Path) -> None:
    resolved_target = target.resolve()
    last_error = None
    for attempt in range(1, 4):
        try:
            run(["xcrun", "simctl", "io", device_udid, "screenshot", str(resolved_target)])
            return
        except subprocess.CalledProcessError as error:
            last_error = error
            print(f"screenshot attempt {attempt} failed; retrying...")
            time.sleep(1.5)
    if last_error:
        raise last_error


def boot_device(name: str) -> str:
    devices = run(["xcrun", "simctl", "list", "devices", "available"]).stdout
    udid = None
    for line in devices.splitlines():
        if name in line:
            match = re.search(r"\(([0-9A-Fa-f-]{36})\)", line)
            if match:
                udid = match.group(1)
            break
    if not udid:
        raise SystemExit(f"Simulator not found: {name}")
    run(["xcrun", "simctl", "boot", udid], check=False)
    run(["xcrun", "simctl", "bootstatus", udid, "-b"])
    return udid


def built_app_path() -> Path:
    build = run(
        [
            "xcodebuild",
            "-project",
            PROJECT,
            "-scheme",
            SCHEME,
            "-configuration",
            "Debug",
            "-destination",
            "generic/platform=iOS Simulator",
            "-showBuildSettings",
        ]
    ).stdout
    build_dir = None
    for line in build.splitlines():
        stripped = line.strip()
        if stripped.startswith("BUILT_PRODUCTS_DIR = "):
            build_dir = stripped.split(" = ", 1)[1]
            break
    if not build_dir:
        raise SystemExit("Could not resolve BUILT_PRODUCTS_DIR")
    app_path = Path(build_dir) / f"{SCHEME}.app"
    if not app_path.exists():
        run(
            [
                "xcodebuild",
                "-project",
                PROJECT,
                "-scheme",
                SCHEME,
                "-destination",
                "generic/platform=iOS Simulator",
                "build",
            ]
        )
    if not app_path.exists():
        raise SystemExit(f"Built app not found: {app_path}")
    return app_path


def capture_locale(device_udid: str, app_path: Path, locale: str, output_root: Path, prefix: str) -> None:
    locale_dir = output_root / locale
    locale_dir.mkdir(parents=True, exist_ok=True)
    run(["xcrun", "simctl", "uninstall", device_udid, BUNDLE_ID], check=False)
    run(["xcrun", "simctl", "install", device_udid, str(app_path)])

    for index, (mode, slug) in enumerate(SCREEN_MODES, start=1):
        run(["xcrun", "simctl", "terminate", device_udid, BUNDLE_ID], check=False)
        run(["xcrun", "simctl", "spawn", device_udid, "defaults", "write", BUNDLE_ID, "ScreenshotMode", "-int", str(mode)])
        run(
            [
                "xcrun",
                "simctl",
                "launch",
                device_udid,
                BUNDLE_ID,
                "-FASTLANE_SNAPSHOT",
                "-AppleLanguages",
                f"({locale})",
                "-AppleLocale",
                locale,
            ],
            check=False,
        )
        time.sleep(4.0 if index == 1 else 2.5)
        target = locale_dir / f"{prefix}-{index:02d}-{slug}.png"
        screenshot_with_retry(device_udid, target)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--locales", default="zh-Hans,en-US,ja,ar")
    parser.add_argument("--iphone", default="iPhone 17 Pro Max")
    parser.add_argument("--ipad", default="iPad Pro 13-inch (M5)")
    parser.add_argument("--output", default="fastlane/screenshots")
    args = parser.parse_args()

    if not shutil.which("xcrun"):
        raise SystemExit("xcrun is required")

    app_path = built_app_path()
    locales = [item.strip() for item in args.locales.split(",") if item.strip()]
    output_root = Path(args.output)

    iphone_udid = boot_device(args.iphone)
    ipad_udid = boot_device(args.ipad)

    for locale in locales:
        capture_locale(iphone_udid, app_path, locale, output_root, "iPhone_67")
        capture_locale(ipad_udid, app_path, locale, output_root, "iPad_129")

    print(f"Captured screenshots for {len(locales)} locales into {output_root}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
