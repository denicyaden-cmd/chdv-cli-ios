#!/usr/bin/env python3
"""Собирает Resources/models_meta.json из каталогов aidostup.site (AIdost) и аишоп.рф (AIShop).

Запуск: python3 scripts/build_models_meta.py [--offline]
--offline берёт уже скачанные /tmp/aishop_models-data.js и /tmp/models-data.js.
"""
import json, os, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Resources", "models_meta.json")

SOURCES = {
    "AIShop": ("https://xn--80aqse7b.xn--p1ai/models-data.js", "/tmp/aishop_models-data.js"),
    "AIdost": ("https://aidostup.site/models-data.js", "/tmp/models-data.js"),
}

COMPANIES = {
    "Google": ("gemini", "8EB5FF"),
    "OpenAI": ("openai", "8FD6CB"),
    "Anthropic": ("claude", "FF9B72"),
    "Zhipu AI": ("zhipu", "B1D6EF"),
    "xAI": ("grok", "C5CCDE"),
    "Alibaba": ("qwen", "A89AFF"),
    "Moonshot AI": ("kimi", "A5BAFF"),
    "Tencent": ("hunyuan", "74C1FF"),
    "NVIDIA": ("nvidia", "BEE985"),
    "DeepSeek": ("deepseek", "789AFF"),
    "MiniMax": ("minimax", "F1A4CC"),
    "StepFun": ("stepfun", "7EB7FF"),
    "Xiaomi": ("xiaomi", "F7A166"),
    "Stealth": ("orbit", "BDA4FF"),
    "Kling": ("kling", "5CE6D0"),
    "Meta": ("orbit", "BDA4FF"),
}

MANUAL = {
    "gpt-4o-transcribe": {"company": "OpenAI", "tierName": "Транскрипция"},
    "gpt-image-2": {"company": "OpenAI", "tierName": "Изображения"},
    "gpt-image-2.5-flare": {"company": "OpenAI", "tierName": "Изображения"},
    "gpt-image-2.5-sunburst": {"company": "OpenAI", "tierName": "Изображения"},
    "gpt-image-2.6-flare": {"company": "OpenAI", "tierName": "Изображения"},
    "gpt-image-2.6-sunburst": {"company": "OpenAI", "tierName": "Изображения"},
    "kling-video-v3": {"company": "Kling", "tierName": "Видео"},
    "minimax-video-h3": {"company": "MiniMax", "tierName": "Видео"},
    "nemotron-3-ultra": {"company": "NVIDIA", "tierName": ""},
}


def load_catalog(url, cache, offline):
    if offline and os.path.exists(cache):
        text = open(cache, encoding="utf-8").read()
    else:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        text = urllib.request.urlopen(req, timeout=30).read().decode("utf-8")
        open(cache, "w", encoding="utf-8").write(text)
    raw = text[text.index("["):text.rindex("]") + 1]
    return {m["id"]: m for m in json.loads(raw)}


def entry(m):
    e = {
        "company": m.get("company", ""),
        "mult": m.get("mult"),
        "tierName": m.get("tierName", ""),
        "ctx": m.get("ctx", 0),
        "out": m.get("out", 0),
    }
    if "rates" in m:
        e["rates"] = m["rates"]
    return e


def main():
    offline = "--offline" in sys.argv
    out = {"companies": {}, "models": {}, "fallback": {}}
    for company, (icon, color) in COMPANIES.items():
        out["companies"][company] = {"icon": "vendor-" + icon, "color": color}

    catalogs = {}
    for provider, (url, cache) in SOURCES.items():
        cat = load_catalog(url, cache, offline)
        catalogs[provider] = cat
        for mid, m in cat.items():
            out["models"][f"{provider}/{mid}"] = entry(m)
        print(provider, "models:", len(cat))

    # резерв: для провайдера без своей записи — из другого каталога (AIShop приоритетнее)
    merged = {}
    for provider in ("AIdost", "AIShop"):
        for mid, m in catalogs[provider].items():
            merged[mid] = entry(m)
    out["fallback"] = merged
    for k, v in MANUAL.items():
        if k not in merged:
            merged[k] = v
            out["fallback"][k] = v

    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print("written", OUT, "provider entries:", len(out["models"]), "fallback:", len(out["fallback"]))


if __name__ == "__main__":
    main()
