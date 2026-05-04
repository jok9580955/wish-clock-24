#!/usr/bin/env python3
import json
import re
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from threading import Lock

APP_DIR = Path("愿望时钟-遇见24小时后的自己")
LOCALIZABLE = APP_DIR / "Localizable.xcstrings"
INFOPLIST = APP_DIR / "InfoPlist.xcstrings"
METADATA = Path("fastlane/metadata")
DOCS = Path("docs")
CACHE_PATH = Path(".translation_cache.json")

LOCALES = [
    "ar",
    "ca",
    "cs",
    "da",
    "de-DE",
    "el",
    "en-AU",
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
    "zh-HK",
    "zh-Hans",
    "zh-Hant",
]

APP_NAME_BY_LOCALE = {
    "ar": "ساعة الأمنيات: أنا بعد 24س",
    "ca": "Rellotge desitjos: jo 24h",
    "cs": "Hodiny přání: já za 24 h",
    "da": "Ønskeur: mig om 24t",
    "de-DE": "Wunschuhr: Ich in 24h",
    "el": "Ρολόι ευχών: εγώ 24ω",
    "en-AU": "Wish Clock: 24h Self",
    "en-GB": "Wish Clock: 24h Self",
    "en-US": "Wish Clock: 24h Self",
    "es-ES": "Reloj de deseos: yo 24h",
    "es-MX": "Reloj de deseos: yo 24h",
    "fi": "Toivekello: minä 24h",
    "fr-CA": "Horloge de voeux: moi 24h",
    "fr-FR": "Horloge de voeux: moi 24h",
    "he": "שעון המשאלות: אני בעוד 24ש",
    "hi": "इच्छा घड़ी: 24 घंटे बाद मैं",
    "hr": "Sat želja: ja za 24h",
    "hu": "Kívánságóra: én 24 óra",
    "id": "Jam Harapan: Aku 24 jam",
    "it": "Orologio desideri: io 24h",
    "ja": "願い時計-24時間後の自分",
    "ko": "소원시계-24시간 후의 나",
    "ms": "Jam Hajat: Saya 24j",
    "nl-NL": "Wensklok: ik over 24u",
    "no": "Ønskeklokke: meg om 24t",
    "pl": "Zegar życzeń: ja za 24h",
    "pt-BR": "Relógio dos desejos: eu 24h",
    "pt-PT": "Relógio dos desejos: eu 24h",
    "ro": "Ceasul dorinței: eu 24h",
    "ru": "Часы желаний: я через 24ч",
    "sk": "Hodiny prianí: ja o 24 h",
    "sv": "Önskeklocka: jag om 24h",
    "th": "นาฬิกาคำขอ: ฉันใน 24ชม",
    "tr": "Dilek Saati: 24s Sonra Ben",
    "uk": "Годинник бажань: я за 24г",
    "vi": "Đồng hồ ước: tôi sau 24h",
    "zh-HK": "願望時鐘-遇見24小時後的自己",
    "zh-Hans": "愿望时钟-遇见24小时后的自己",
    "zh-Hant": "願望時鐘-遇見24小時後的自己",
}

GOOGLE_TARGET = {
    "ar": "ar",
    "ca": "ca",
    "cs": "cs",
    "da": "da",
    "de-DE": "de",
    "el": "el",
    "en-AU": "en",
    "en-GB": "en",
    "en-US": "en",
    "es-ES": "es",
    "es-MX": "es",
    "fi": "fi",
    "fr-CA": "fr",
    "fr-FR": "fr",
    "he": "iw",
    "hi": "hi",
    "hr": "hr",
    "hu": "hu",
    "id": "id",
    "it": "it",
    "ja": "ja",
    "ko": "ko",
    "ms": "ms",
    "nl-NL": "nl",
    "no": "no",
    "pl": "pl",
    "pt-BR": "pt",
    "pt-PT": "pt",
    "ro": "ro",
    "ru": "ru",
    "sk": "sk",
    "sv": "sv",
    "th": "th",
    "tr": "tr",
    "uk": "uk",
    "vi": "vi",
    "zh-HK": "zh-TW",
    "zh-Hans": "zh-CN",
    "zh-Hant": "zh-TW",
}

EN_LOCALES = {"en-AU", "en-GB", "en-US"}
CJK_RE = re.compile(r"[\u3400-\u9fff]")
MAX_WORKERS = 16

ZH_HANT_OVERRIDES = {
    "zh-HK": {
        "愿望24小时": "願望24小時",
        "简体中文": "簡體中文",
        "繁體中文": "繁體中文",
        "香港繁體中文": "香港繁體中文",
    },
    "zh-Hant": {
        "愿望24小时": "願望24小時",
        "简体中文": "簡體中文",
        "繁體中文": "繁體中文",
        "香港繁體中文": "香港繁體中文",
    },
}

FIXED_ZH_TO_EN = {
    "愿望24小时": "Wish 24h",
    "简体中文": "Simplified Chinese",
    "繁體中文": "Traditional Chinese",
    "香港繁體中文": "Traditional Chinese (Hong Kong)",
    "日本語": "Japanese",
}

FIXED_BY_LOCALE = {
    "zh-Hans": {
        "Wish 24h": "愿望24小时",
        "One wish. 24h proof.": "一个愿望，24小时见证",
        "Start a 24-hour promise to your future self.": "给 24 小时后的自己一个承诺。",
    },
    "zh-HK": {
        "Wish 24h": "願望24小時",
        "One wish. 24h proof.": "一個願望，24小時見證",
        "Start a 24-hour promise to your future self.": "給 24 小時後的自己一個承諾。",
    },
    "zh-Hant": {
        "Wish 24h": "願望24小時",
        "One wish. 24h proof.": "一個願望，24小時見證",
        "Start a 24-hour promise to your future self.": "給 24 小時後的自己一個承諾。",
    },
}

PLACEHOLDER_RE = re.compile(r"\\\([^)]*\)")
cache: dict[str, str] = {}
cache_lock = Lock()

EN_SOURCE_OVERRIDES = {
    "愿望24小时": "Wish 24h",
    "当前愿望": "Current Wish",
    "档案馆": "Archive",
    "性格问卷": "Personality",
    "设置": "Settings",
    "新建愿望": "New Wish",
    "自拍录像许愿，倒计时见证": "Selfie wishes with a 24-hour countdown",
    "只保存到本机。记录今天的愿望，24 小时后把答案交还给未来的自己。": "Stored only on this device. Record today’s wish and let your future self answer in 24 hours.",
    "还没有正在倒计时的愿望": "No active wish countdown",
    "写下一个清晰的小愿望，留下自拍或视频证据，让 24 小时后的自己来回应。": "Write one clear wish, add selfie or video proof, and let your future self respond after 24 hours.",
    "创建愿望": "Create Wish",
    "许愿影像": "Wish Media",
    "已保存愿望视频": "Wish video saved",
    "自拍视频": "Selfie Video",
    "相册导入": "Import from Photos",
    "分享当前愿望": "Share Current Wish",
    "停止本轮": "Stop Round",
    "24 小时已完成": "24 Hours Complete",
    "写下这次愿望的结果": "Write the outcome of this wish",
    "归档本条许愿视频": "Archive This Wish",
    "倒计时从创建的这一刻开始。把愿望说清楚，未来的你才知道该如何回应。": "The countdown starts now. Make the wish clear so your future self knows how to respond.",
    "愿望标题": "Wish Title",
    "给 24 小时后的自己留一句话": "Leave a note for your self 24 hours from now",
    "取消": "Cancel",
    "开始": "Start",
    "愿望类型": "Wish Type",
    "自拍或证据": "Selfie or Proof",
    "已添加视频": "Video Added",
    "自拍": "Selfie",
    "相册": "Photos",
    "24 小时后提醒我": "Remind me after 24 hours",
    "归档时生成复盘提示": "Create review prompts when archiving",
    "显示方式": "View Mode",
    "暂无归档愿望": "No archived wishes",
    "完成一轮 24 小时见证后，它会留在这里。": "Completed 24-hour wishes will appear here.",
    "愿望档案馆": "Wish Archive",
    "再来一轮": "Start Again",
    "分享": "Share",
    "删除": "Delete",
    "心愿性格问卷": "Wish Personality Quiz",
    "不是占卜结论，而是帮你选择更适合自己的愿望行动节奏。": "Not fortune telling, just a way to choose a better action rhythm for your wish.",
    "免费版本，无内购模块": "Free version, no in-app purchases",
    "价格请在 App Store Connect 的价格与销售范围中设置": "Set price and availability in App Store Connect",
    "已准备 39 个语言市场的本地化占位": "39 locale slots are prepared",
    "愿望、照片和问卷只保存在本机": "Wishes, photos, and quiz answers stay on device",
    "24 小时后提醒": "24-hour reminder",
    "归档复盘提示": "Archive review prompts",
    "可见证": "Ready",
    "未来的自己": "Future Self",
    "24 小时提醒": "24-hour reminder",
    "愿望倒计时完成": "Wish countdown complete",
    "\\(entry.title) 已经走过 24 小时，回来见证此刻。": "\\(entry.title) has completed 24 hours. Come back to witness this moment.",
    "\\(store.completedWishes.count) 条记录": "\\(store.completedWishes.count) records",
    "我的愿望「\\(title)」完成了一段 24 小时倒计时。\\(proofNote)": "My wish \"\\(title)\" completed a 24-hour countdown. \\(proofNote)",
    "我提前结束了这次 24 小时见证。": "I ended this 24-hour witness early.",
    "已完成这次 24 小时见证。": "This 24-hour witness is complete.",
}

LOCALE_VALUE_OVERRIDES = {
    ("Share", "de-DE", "en"): "Teilen",
    ("Wish 24h", "ar", "en"): "Wish 24h",
    ("Wish 24h", "ca", "en"): "Wish 24h",
    ("Wish 24h", "cs", "en"): "Wish 24h",
    ("Wish 24h", "da", "en"): "Wish 24h",
    ("Wish 24h", "de-DE", "en"): "Wish 24h",
    ("Wish 24h", "el", "en"): "Wish 24h",
    ("Wish 24h", "es-ES", "en"): "Wish 24h",
    ("Wish 24h", "es-MX", "en"): "Wish 24h",
    ("Wish 24h", "fi", "en"): "Wish 24h",
    ("Wish 24h", "fr-CA", "en"): "Wish 24h",
    ("Wish 24h", "fr-FR", "en"): "Wish 24h",
    ("Wish 24h", "he", "en"): "Wish 24h",
    ("Wish 24h", "hi", "en"): "Wish 24h",
    ("Wish 24h", "hr", "en"): "Wish 24h",
    ("Wish 24h", "hu", "en"): "Wish 24h",
    ("Wish 24h", "id", "en"): "Wish 24h",
    ("Wish 24h", "it", "en"): "Wish 24h",
    ("Wish 24h", "ja", "en"): "Wish 24h",
    ("Wish 24h", "ko", "en"): "Wish 24h",
    ("Wish 24h", "ms", "en"): "Wish 24h",
    ("Wish 24h", "nl-NL", "en"): "Wish 24h",
    ("Wish 24h", "no", "en"): "Wish 24h",
    ("Wish 24h", "pl", "en"): "Wish 24h",
    ("Wish 24h", "pt-BR", "en"): "Wish 24h",
    ("Wish 24h", "pt-PT", "en"): "Wish 24h",
    ("Wish 24h", "ro", "en"): "Wish 24h",
    ("Wish 24h", "ru", "en"): "Wish 24h",
    ("Wish 24h", "sk", "en"): "Wish 24h",
    ("Wish 24h", "sv", "en"): "Wish 24h",
    ("Wish 24h", "th", "en"): "Wish 24h",
    ("Wish 24h", "tr", "en"): "Wish 24h",
    ("Wish 24h", "uk", "en"): "Wish 24h",
    ("Wish 24h", "vi", "en"): "Wish 24h",
}


def protect_placeholders(text: str) -> tuple[str, dict[str, str]]:
    placeholders: dict[str, str] = {}

    def replace(match: re.Match[str]) -> str:
        token = f"__PH{len(placeholders)}__"
        placeholders[token] = match.group(0)
        return token

    protected = PLACEHOLDER_RE.sub(replace, text)
    if "Wish 24h" in protected:
        token = f"__PH{len(placeholders)}__"
        placeholders[token] = "Wish 24h"
        protected = protected.replace("Wish 24h", token)
    return protected, placeholders


def restore_placeholders(text: str, placeholders: dict[str, str]) -> str:
    for token, original in placeholders.items():
        text = text.replace(token, original)
        text = text.replace(token.lower(), original)
        text = text.replace(token.replace("_", " "), original)
    return text


def contains_cjk(text: str) -> bool:
    return bool(CJK_RE.search(text))


def cache_key(source: str, target: str, text: str) -> str:
    return json.dumps([source, target, text], ensure_ascii=False)


def load_cache() -> None:
    global cache
    if CACHE_PATH.exists():
        cache = json.loads(CACHE_PATH.read_text(encoding="utf-8"))


def save_cache() -> None:
    with cache_lock:
        snapshot = dict(cache)
    CACHE_PATH.write_text(json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def google_translate(text: str, source: str, target: str) -> str:
    key = cache_key(source, target, text)
    with cache_lock:
        if key in cache:
            return cache[key]

    query = urllib.parse.urlencode(
        {
            "client": "gtx",
            "sl": source,
            "tl": target,
            "dt": "t",
            "q": text,
        }
    )
    url = f"https://translate.googleapis.com/translate_a/single?{query}"
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    last_error = None
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=12) as response:
                payload = json.loads(response.read().decode("utf-8"))
            translated = "".join(part[0] for part in payload[0] if part and part[0])
            with cache_lock:
                cache[key] = translated
            return translated
        except Exception as error:
            last_error = error
            time.sleep(0.7 + attempt)
    raise RuntimeError(f"translation failed {source}->{target}: {text!r}: {last_error}")


def translate_text(text: str, locale: str, source: str) -> str:
    if not text.strip():
        return text
    if locale == "zh-Hans" and source == "zh-CN":
        return text
    if locale in ZH_HANT_OVERRIDES and text in ZH_HANT_OVERRIDES[locale]:
        return ZH_HANT_OVERRIDES[locale][text]
    if (text, locale, source) in LOCALE_VALUE_OVERRIDES:
        return LOCALE_VALUE_OVERRIDES[(text, locale, source)]
    if source == "zh-CN" and locale in EN_LOCALES and text in EN_SOURCE_OVERRIDES:
        return EN_SOURCE_OVERRIDES[text]
    if source == "zh-CN" and locale in EN_LOCALES and text in FIXED_ZH_TO_EN:
        return FIXED_ZH_TO_EN[text]
    if locale in FIXED_BY_LOCALE and text in FIXED_BY_LOCALE[locale]:
        return FIXED_BY_LOCALE[locale][text]
    if locale in EN_LOCALES and source == "zh-CN":
        target = "en"
    else:
        target = GOOGLE_TARGET.get(locale)
    if target is None:
        return text

    protected, placeholders = protect_placeholders(text)
    translated = google_translate(protected, source, target)
    return restore_placeholders(translated, placeholders)


def translate_many(items: list[tuple[str, str, str]]) -> dict[tuple[str, str, str], str]:
    unique = sorted(set(items))
    results: dict[tuple[str, str, str], str] = {}
    with ThreadPoolExecutor(max_workers=MAX_WORKERS) as executor:
        future_map = {
            executor.submit(translate_text, text, locale, source): (text, locale, source)
            for text, locale, source in unique
        }
        completed = 0
        for future in as_completed(future_map):
            item = future_map[future]
            results[item] = future.result()
            completed += 1
            if completed % 100 == 0:
                print(f"  translated {completed}/{len(unique)}", flush=True)
                save_cache()
    save_cache()
    return results


def translate_catalog(path: Path) -> None:
    catalog = json.loads(path.read_text(encoding="utf-8"))
    print(f"Translating {path}...", flush=True)

    english_tasks: list[tuple[str, str, str]] = []
    for entry in catalog.get("strings", {}).values():
        source_value = (
            entry.get("localizations", {})
            .get("zh-Hans", {})
            .get("stringUnit", {})
            .get("value")
        )
        if not source_value:
            continue
        current_en = (
            entry.get("localizations", {})
            .get("en-US", {})
            .get("stringUnit", {})
            .get("value", "")
        )
        if source_value not in EN_SOURCE_OVERRIDES and (not current_en or contains_cjk(current_en)):
            english_tasks.append((source_value, "en-US", "zh-CN"))

    english = translate_many(english_tasks) if english_tasks else {}

    locale_tasks: list[tuple[str, str, str]] = []
    entries: list[tuple[dict, str]] = []
    for entry in catalog.get("strings", {}).values():
        if "nb" in entry.get("localizations", {}):
            entry["localizations"]["no"] = entry["localizations"].pop("nb")
        source_value = (
            entry.get("localizations", {})
            .get("zh-Hans", {})
            .get("stringUnit", {})
            .get("value")
        )
        if not source_value:
            continue
        current_en = (
            entry.get("localizations", {})
            .get("en-US", {})
            .get("stringUnit", {})
            .get("value", "")
        )
        english_value = EN_SOURCE_OVERRIDES.get(source_value, english.get((source_value, "en-US", "zh-CN"), current_en))
        if not english_value or contains_cjk(english_value):
            english_value = translate_text(source_value, "en-US", "zh-CN")
        entries.append((entry, english_value))
        entry["localizations"] = {k: v for k, v in entry.get("localizations", {}).items() if k in LOCALES}
        for locale in LOCALES:
            if locale in {"zh-Hans", "zh-HK", "zh-Hant"}:
                task = (source_value, locale, "zh-CN")
            elif locale in EN_LOCALES:
                task = (source_value, locale, "zh-CN")
            else:
                task = (english_value, locale, "en")
            locale_tasks.append(task)

    translated = translate_many(locale_tasks)
    for entry, english_value in entries:
        source_value = entry["localizations"].get("zh-Hans", {}).get("stringUnit", {}).get("value")
        for locale in LOCALES:
            if locale in {"zh-Hans", "zh-HK", "zh-Hant"}:
                key = (source_value, locale, "zh-CN")
            elif locale in EN_LOCALES:
                key = (source_value, locale, "zh-CN")
            else:
                key = (english_value, locale, "en")
            entry["localizations"][locale] = {
                "stringUnit": {
                    "state": "translated",
                    "value": translated[key],
                }
            }
    path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def translate_metadata() -> None:
    print("Translating fastlane metadata...", flush=True)
    source_dir = METADATA / "en-US"
    source_values = {
        file.name: file.read_text(encoding="utf-8").strip()
        for file in source_dir.glob("*.txt")
        if file.name not in {"privacy_url.txt", "support_url.txt"}
    }
    source_values["subtitle.txt"] = "One wish. 24h proof."
    short_subtitle = "24h wish proof"

    tasks = []
    for locale in LOCALES:
        for filename, source_text in source_values.items():
            if filename == "name.txt":
                continue
            tasks.append((source_text, locale, "en"))
        tasks.append((short_subtitle, locale, "en"))
    translated_values = translate_many(tasks)

    for locale in LOCALES:
        target_dir = METADATA / locale
        target_dir.mkdir(parents=True, exist_ok=True)
        for filename, source_text in source_values.items():
            if filename == "name.txt":
                translated = APP_NAME_BY_LOCALE[locale]
            else:
                translated = translated_values[(source_text, locale, "en")]
            if filename == "keywords.txt":
                translated = translated.replace("，", ",")
                translated = translated.replace("、", ",")
                if len(translated) > 100:
                    translated = source_text
            if filename == "subtitle.txt" and len(translated) > 30:
                translated = translated_values[(short_subtitle, locale, "en")]
                if len(translated) > 30:
                    translated = "Wish 24h"
            if filename == "promotional_text.txt" and len(translated) > 170:
                translated = source_text
            (target_dir / filename).write_text(translated.strip() + "\n", encoding="utf-8")


def translate_docs() -> None:
    print("Translating privacy/support docs...", flush=True)
    privacy_en = """<!doctype html><html lang="{locale}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{privacy_title}</title></head><body><main><h1>{privacy_title}</h1><p>{p1}</p><p>{p2}</p><p>{p3}</p><p>{p4}</p><p>{date}</p></main></body></html>
"""
    support_en = """<!doctype html><html lang="{locale}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{support_title}</title></head><body><main><h1>{support_title}</h1><p>{s1}</p><p>{s2}</p></main></body></html>
"""
    parts = {
        "privacy_title": "Wish Clock: 24h Self Privacy Policy",
        "support_title": "Wish Clock: 24h Self Support",
        "p1": "Wish Clock: 24h Self helps users record wishes, run a 24-hour countdown, attach selfie or video evidence, answer a personality quiz, and receive local reminders.",
        "p2": "The app does not require login, does not include in-app purchases, and does not intentionally upload wishes, photos, videos, or quiz answers. User content is stored locally on the device by default.",
        "p3": "If notification permission is granted, it is used for the 24-hour countdown reminder. If camera, microphone, or photo library permission is granted, it is used only to capture, record, or choose wish media.",
        "p4": "For support, use the developer support link provided on the App Store listing.",
        "date": "Effective date: 2026-05-04",
        "s1": "If you need help with wish records, countdown reminders, camera, photo library, or the archive, contact the developer through the App Store support link.",
        "s2": "Please include your device model, iOS version, app version, and steps to reproduce the issue.",
    }
    tasks = [(value, locale, "en") for locale in LOCALES for value in parts.values()]
    translated_values = translate_many(tasks)
    for locale in LOCALES:
        translated = {key: translated_values[(value, locale, "en")] for key, value in parts.items()}
        if locale == "zh-Hans":
            translated.update(
                {
                    "privacy_title": "愿望时钟-遇见24小时后的自己 隐私政策",
                    "support_title": "愿望时钟-遇见24小时后的自己 支持",
                    "date": "生效日期：2026-05-04",
                }
            )
        elif locale in {"zh-HK", "zh-Hant"}:
            translated.update(
                {
                    "privacy_title": "願望時鐘-遇見24小時後的自己 隱私政策",
                    "support_title": "願望時鐘-遇見24小時後的自己 支援",
                    "date": "生效日期：2026-05-04",
                }
            )
        doc_dir = DOCS / locale
        doc_dir.mkdir(parents=True, exist_ok=True)
        (doc_dir / "privacy.html").write_text(privacy_en.format(locale=locale, **translated), encoding="utf-8")
        (doc_dir / "support.html").write_text(support_en.format(locale=locale, **translated), encoding="utf-8")


def main() -> int:
    load_cache()
    translate_catalog(LOCALIZABLE)
    translate_catalog(INFOPLIST)
    translate_metadata()
    translate_docs()
    save_cache()
    print("Translated UI, InfoPlist, metadata, and privacy/support pages for 39 locales.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
