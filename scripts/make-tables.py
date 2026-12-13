#!/usr/bin/env python3
"""Generate the data in App/Resources that does not come with the engine release.

  Tables/hanzi.tsv       char, radical character, residual strokes, total strokes   (部首 / 笔画)
  Tables/emoji-zh.tsv    Chinese word, emoji...                                     (表情 mode)
  Engine/msime-others.db the engine's emoji database (docs/data-formats.md §12), so the engine
                         mixes emoji into pinyin candidates itself
  OpenCC/*.txt           OpenCC dictionaries for the Traditional input mode (converted by the host)

Sources, all pinned:
  - Unihan (Unicode License v3) for radicals and strokes.
  - rime-ice opencc/emoji.txt (GPL-3.0, the same project msime-pinyin.db is built from): the
    word → emoji suggestions an input method should make, already curated for typing.
  - Unicode emoji-test.txt (Unicode License v3) for qualified forms, categories and order.
  - The vendored msime-pinyin.db for each word's reading, so words read as the engine reads them.
  - OpenCC (Apache-2.0) dictionaries, copied as they are, with the license.

Rerun after bumping a version (needs scripts/fetch-engine.sh first); the outputs are committed.
"""
import io
import re
import sqlite3
import unicodedata
import urllib.request
import zipfile
from pathlib import Path

UCD_VERSION = "18.0.0"
EMOJI_VERSION = UCD_VERSION
RIME_ICE_COMMIT = "31ab2d1b4d0b12e94ec7346d9994998c4b02ff25"
OPENCC_TAG = "ver.1.4.2"
OPENCC_FILES = ["STPhrases", "STCharacters", "TWPhrases", "TWVariantsPhrases", "TWVariants",
                "HKVariantsPhrases", "HKVariants", "TSCharacters"]
ROOT = Path(__file__).resolve().parent.parent
TABLES = ROOT / "App" / "Resources" / "Tables"
ENGINE = ROOT / "App" / "Resources" / "Engine"
OPENCC = ROOT / "App" / "Resources" / "OpenCC"
PINYIN_DB = ROOT / "Vendor" / "data" / "msime-pinyin.db"

# Simplified radical forms (kRSUnicode "n'"), keyed by Kangxi radical number.
SIMPLIFIED_RADICALS = {
    120: "纟", 147: "见", 149: "讠", 154: "贝", 159: "车", 167: "钅", 169: "门", 178: "韦",
    181: "页", 182: "风", 184: "饣", 187: "马", 195: "鱼", 196: "鸟", 197: "卤", 199: "麦",
    205: "黾", 210: "齐", 211: "齿", 212: "龙", 213: "龟",
}


def fetch(url: str) -> bytes:
    print("fetching", url)
    with urllib.request.urlopen(url) as response:
        return response.read()


def hanzi_table() -> list[str]:
    archive = zipfile.ZipFile(io.BytesIO(fetch(f"https://www.unicode.org/Public/{UCD_VERSION}/ucd/Unihan.zip")))
    fields: dict[str, dict[str, str]] = {}
    for name in archive.namelist():
        for line in archive.read(name).decode("utf-8").splitlines():
            if not line.startswith("U+"):
                continue
            code, key, value = line.split("\t", 2)
            if key in ("kRSUnicode", "kTotalStrokes"):
                fields.setdefault(code, {})[key] = value
    rows = []
    for code, values in fields.items():
        cp = int(code[2:], 16)
        if not (0x3400 <= cp <= 0x9FFF) or "kRSUnicode" not in values or "kTotalStrokes" not in values:
            continue
        match = re.match(r"(\d+)('*)\.(-?\d+)", values["kRSUnicode"].split()[0])
        radical, simplified, residual = int(match[1]), bool(match[2]), int(match[3])
        radical_char = SIMPLIFIED_RADICALS.get(radical) if simplified else None
        radical_char = radical_char or unicodedata.normalize("NFKC", chr(0x2F00 + radical - 1))
        strokes = int(values["kTotalStrokes"].split()[0])
        rows.append((cp, f"{chr(cp)}\t{radical_char}\t{residual}\t{strokes}"))
    return [row for _, row in sorted(rows)]


def emoji_order() -> dict[str, tuple[str, int]]:
    """Fully qualified emoji → (category, Unicode order), keyed also by the FE0F-less spelling."""
    text = fetch(f"https://www.unicode.org/Public/{UCD_VERSION}/emoji/emoji-test.txt").decode("utf-8")
    order: dict[str, tuple[str, int]] = {}
    group, index = "", 0
    for line in text.splitlines():
        if line.startswith("# group:"):
            group = line.split(":", 1)[1].strip().replace(" & ", " and ").capitalize()
        elif "; fully-qualified" in line:
            emoji = line.split("#", 1)[1].split()[0]
            index += 1
            order.setdefault(emoji, (group, index))
            order.setdefault(emoji.replace("\ufe0f", ""), (group, index))
    return order


def readings() -> dict[str, tuple[str, str, int]]:
    """Word → (quanpin key, jianpin, weight) of its most frequent reading in msime-pinyin.db."""
    best: dict[str, tuple[str, str, int]] = {}
    db = sqlite3.connect(f"file:{PINYIN_DB}?mode=ro", uri=True)
    tables = [r[0] for r in db.execute("select name from sqlite_master where type='table' and name like 'tbl_%'")]
    for table in tables:
        for key, jp, value, weight in db.execute(f'select key, jp, value, weight from "{table}"'):
            if value not in best or weight > best[value][2]:
                best[value] = (key, jp, weight)
    return best


def read_word(word: str, words: dict[str, tuple[str, str, int]]) -> tuple[str, str] | None:
    if word in words:
        return words[word][0], words[word][1]
    syllables = [words.get(char) for char in word]
    if not all(syllables):
        return None
    return "'".join(s[0] for s in syllables), "".join(s[1] for s in syllables)


def emoji_data() -> tuple[list[str], list[tuple[str, str, int, str, str]], list[tuple[str, str, int]]]:
    order = emoji_order()
    words = readings()
    source = fetch(f"https://raw.githubusercontent.com/iDvel/rime-ice/{RIME_ICE_COMMIT}/opencc/emoji.txt").decode("utf-8")
    suggestions: list[str] = []
    per_emoji: dict[str, dict[str, list[str]]] = {}
    keys: set[tuple[str, str, int]] = set()
    for line in source.splitlines():
        if "\t" not in line:
            continue
        word, targets = line.split("\t", 1)
        emojis = []
        for target in targets.split()[1:]:
            qualified = target if target in order else next((e for e in order if e.replace("\ufe0f", "") == target.replace("\ufe0f", "")), None)
            if qualified and order[qualified][1] and qualified not in emojis:
                emojis.append(qualified)
        reading = read_word(word, words)
        if not emojis or not reading:
            continue
        suggestions.append(f"{word}\t{' '.join(emojis)}")
        full = reading[0].replace("'", "")
        for emoji in emojis:
            entry = per_emoji.setdefault(emoji, {"keywords": [], "pinyin": []})
            if word not in entry["keywords"]:
                entry["keywords"].append(word)
                entry["pinyin"].append(full)
            rank = order[emoji][1]
            keys.add((full, emoji, rank))
            if len(reading[1]) > 1:
                keys.add((reading[1], emoji, rank))
    rows = [(emoji, order[emoji][0], order[emoji][1], " ".join(e["keywords"]), " ".join(e["pinyin"]))
            for emoji, e in per_emoji.items()]
    return suggestions, rows, sorted(keys)


def write_others_db(rows, keys) -> None:
    ENGINE.mkdir(parents=True, exist_ok=True)
    path = ENGINE / "msime-others.db"
    path.unlink(missing_ok=True)
    db = sqlite3.connect(path)
    db.executescript("""
        CREATE TABLE emoji (emoji TEXT NOT NULL, category TEXT NOT NULL, sort_order INTEGER NOT NULL,
            keywords TEXT NOT NULL, pinyin TEXT NOT NULL, PRIMARY KEY (emoji)) WITHOUT ROWID;
        CREATE INDEX idx_emoji_category_order ON emoji(category, sort_order);
        CREATE TABLE emoji_pinyin (key TEXT NOT NULL, emoji TEXT NOT NULL, sort_order INTEGER NOT NULL,
            PRIMARY KEY (key, emoji)) WITHOUT ROWID;
        CREATE TABLE kaomoji (pinyin TEXT NOT NULL, jianpin TEXT NOT NULL, kaomoji TEXT NOT NULL,
            sort_order INTEGER NOT NULL, PRIMARY KEY (pinyin, jianpin, kaomoji)) WITHOUT ROWID;
        CREATE INDEX idx_kaomoji_jianpin ON kaomoji(jianpin);
        CREATE TABLE kaomoji_catalog (kaomoji TEXT NOT NULL, sort_order INTEGER NOT NULL,
            keywords TEXT NOT NULL, PRIMARY KEY (kaomoji)) WITHOUT ROWID;
        CREATE TABLE symbol_catalog (symbol TEXT NOT NULL, category TEXT NOT NULL, parent_category TEXT NOT NULL,
            sort_order INTEGER NOT NULL, keywords TEXT NOT NULL, PRIMARY KEY (symbol, category)) WITHOUT ROWID;
        CREATE INDEX idx_symbol_catalog_parent_order ON symbol_catalog(parent_category, sort_order);
        CREATE TABLE metadata(name TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
        INSERT INTO metadata(name, value) VALUES('format_version', '1');
    """)
    db.executemany("INSERT INTO emoji VALUES (?, ?, ?, ?, ?)", rows)
    db.executemany("INSERT OR IGNORE INTO emoji_pinyin VALUES (?, ?, ?)", keys)
    db.commit()
    db.execute("VACUUM")
    db.close()


def opencc() -> None:
    OPENCC.mkdir(parents=True, exist_ok=True)
    base = f"https://raw.githubusercontent.com/BYVoid/OpenCC/{OPENCC_TAG}"
    for name in OPENCC_FILES:
        (OPENCC / f"{name}.txt").write_bytes(fetch(f"{base}/data/dictionary/{name}.txt"))
    (OPENCC / "LICENSE-OpenCC.txt").write_bytes(fetch(f"{base}/LICENSE"))


def main() -> None:
    opencc()
    TABLES.mkdir(parents=True, exist_ok=True)
    (TABLES / "hanzi.tsv").write_text(
        f"# Generated by scripts/make-tables.py from Unihan {UCD_VERSION}. Unicode License v3.\n"
        + "\n".join(hanzi_table()) + "\n", encoding="utf-8")
    suggestions, rows, keys = emoji_data()
    (TABLES / "emoji-zh.tsv").write_text(
        f"# Generated by scripts/make-tables.py from rime-ice {RIME_ICE_COMMIT[:12]} (GPL-3.0) and "
        f"Unicode emoji {EMOJI_VERSION}.\n" + "\n".join(suggestions) + "\n", encoding="utf-8")
    write_others_db(rows, keys)
    print(f"wrote {TABLES} and {ENGINE}: {len(rows)} emoji, {len(keys)} pinyin keys, {len(suggestions)} words")


if __name__ == "__main__":
    main()
