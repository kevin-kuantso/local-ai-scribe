# local-ai-scribe

[![CI](https://github.com/kevin-kuantso/local-ai-scribe/actions/workflows/ci.yml/badge.svg)](https://github.com/kevin-kuantso/local-ai-scribe/actions/workflows/ci.yml) [![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

> **[English Version](README.md)**

本機音訊/影片 → 逐字稿，使用開源 Whisper 模型。第一次執行會自動建立 isolated venv 並下載依賴，模型按需從 Hugging Face 下載。無雲端 API、無需手動設定。

## Demo

![local-ai-scribe：錄音 → 逐字稿 → 標記待確認值 → 筆記](docs/demo.gif)

*全程在裝置本機——開源 Whisper 轉錄，`analyze.py` 標出每個該核對的數字／日期／名稱，agent 再把不確定性帶進筆記。*

---

## 已測試平台

| 平台 | 內建模型（tiny … large-v3-turbo） | HF 自動轉檔（BELLE-2 等） | 狀態 |
|---|---|---|---|
| **macOS 14（Apple Silicon）** | ✓ CI smoke-test | 應可運作（ARM64 torch wheel 可用） | 已測試 |
| **macOS 13（Intel）** | ✓ CI smoke-test | ⚠ Python 3.9 + 大模型可能 segfault，建議改 Python 3.11 | 已測試 |
| **Linux（Ubuntu）** | ✓ CI smoke-test | 應可運作 | 已測試 |
| **Windows（Git Bash）** | 腳本有寫但尚未 CI 驗證 | 未測試 | 未確認 |

從 repo 根目錄跑 `bash tests/smoke.sh` 可驗證本機環境。Smoke test 跑 bootstrap → probe → transcribe 全流程，用 3 秒測試音訊 + `tiny` 模型（~75MB 一次性下載）。模型快取後約 30 秒完成。

CI 對每次 push 自動執行。

---

## 快速開始

將此 repo clone 到你的 agent skills 目錄，然後用自然語言描述任務即可。

```bash
# Claude Code
git clone https://github.com/kevin-kuantso/local-ai-scribe ~/.claude/skills/local-ai-scribe
# 或將此 repo 的內容複製到 ~/.claude/skills/local-ai-scribe/

# Cursor
git clone https://github.com/kevin-kuantso/local-ai-scribe /path/to/project/.cursor/rules/local-ai-scribe

# 其他 agent — 將 SKILL.md 作為 system prompt 載入
```

### 對話範例（Claude Code）

```
幫我把 ~/Downloads/meeting.mp3 轉成繁中逐字稿

~/Movies/lecture.mp4 做 SRT 字幕，英文，含字級時間戳

~/Downloads/podcast.m4a 用 BELLE 中文模型轉 JSON，要時間戳
```

當對話中出現音訊/影片檔案路徑加上「逐字稿 / 字幕 / transcribe / subtitles / speech to text / SRT / VTT」等關鍵字時，skill 會自動觸發。

---

## 範例：錄音 → 筆記

用最快的 `tiny` 模型實跑一段 standup 片段——刻意展示真實聽錯，不是精選的最佳情況：

**1. 轉錄**
```bash
bash scripts/transcribe.sh --input standup.wav --language en --output-format json
```
```text
Okay, for the two three launch, Maria owns the API stack to Friday the 14th. The budget is $25,000.
```
注意聽錯：`Q3` → 「two three」、`spec` → 「stack」。`tiny` 是速度檔；預設的 `large-v3-turbo`（或繁中的 BELLE-2 模型）好很多，再加 domain priming 可修掉多數專有名詞誤判。

**2. 標出該核對的地方**
```bash
python3 scripts/analyze.py standup.json
```
```json
{"verdict": "ok", "score": 0.86, "low_confidence_count": 2}
# ...接著印出 2 個被標記的片段（JSON 陣列，即下方「需確認」項目）
```
兩句都被標 `number_date_unit`——所有數字、日期、金額都會被挑出來複核，因為這些最不能聽錯。

**3. agent 寫成筆記**（套用 [`references/summary-templates.md`](references/summary-templates.md) 的模板）：
```markdown
## TL;DR
Q3 launch 規劃——負責人與預算已指派。

## Action items
— Maria / 負責 API spec / 週五（14 號）前

## ⚠ Verify (low-confidence)
- 「two three launch」→ 可能是 **Q3**
- 「API stack」→ 可能是 **API spec**
- 日期「14 號」與金額「$25,000」——請對照錄音確認
```
不確定的部分會**帶進筆記**而非默默丟掉——你會清楚知道要回頭核對哪些。

---

## 使用方式

設計原則：**使用者不應該需要事先設定任何東西**。第一次呼叫時會：

1. 確認 Python 3.9+ 在 PATH 上（若無則顯示安裝指引並中止）
2. 在 `~/.claude/skills/local-ai-scribe/.venv` 建立 isolated venv
3. `pip install` whisper-ctranslate2（含 faster-whisper + CTranslate2）
4. 若 ffmpeg 缺失只 warn 不中止（原生 `.wav` 仍可運作）
5. 自動偵測 GPU/CPU（CUDA float16 / CPU int8）
6. 從 Hugging Face 下載指定模型（快取於 `~/.cache/huggingface/`）

之後的執行會跳過 1–4 步；只有用新模型時才會觸發下載。

### 直接用 CLI

```bash
bash ~/.claude/skills/local-ai-scribe/scripts/transcribe.sh \
  --input <audio_or_video_file> \
  --language <zh|en|ja|...> \
  --output-format <txt|json|srt|vtt|all> \
  --model <model_name>
```

執行 `transcribe.sh --help` 查看完整 flag 清單。

---

## 先決條件

| 元件 | 必需？ | 自動安裝？ | 手動安裝 |
|------|--------|------------|----------|
| **Python 3.9+** | 是 | 否 — 必須先在 PATH 上 | macOS：`brew install python@3.11` · Windows：`winget install Python.Python.3.11` |
| **whisper-ctranslate2**（含 faster-whisper、CTranslate2） | 是 | **是** | 手動：`.venv/bin/python -m pip install -U whisper-ctranslate2` |
| **ffmpeg** | 處理 `.mp3`/`.m4a`/`.mp4`/`.mov` 等都需要 | 否 — 只 warn 繼續 | macOS：`brew install ffmpeg` · Windows：`winget install Gyan.FFmpeg` |
| **NVIDIA CUDA** | 想用 GPU 才需要 | 否 | RTX 40 系列：CUDA 12.4+ · RTX 50 系列（Blackwell）：CUDA 12.8+ — 沒裝自動退回 CPU |
| **HF 網路** | 僅首次下載每個模型需要 | 是 | 提前 warm：對每個會用到的 `--model` 各跑一次 |

若 Python 不存在，bootstrap 會直接顯示安裝指令並退出。其他元件都會優雅降級。

---

## Workflow

```
使用者提到音訊/影片檔案 → Skill 觸發 → Bootstrap（僅首次）
→ 自動偵測 GPU/CPU → 缺模型則下載 → 跑 faster-whisper（VAD filter 預設開）
→ 輸出 txt/json/srt/vtt 到輸入檔目錄 → Agent 讀取並呈現
```

---

## 核心功能

| 功能 | 說明 |
|------|------|
| **零設定 bootstrap** | 首次執行自動建 venv 並 pip install 所有依賴，不污染系統 Python |
| **雙 venv 隔離** | 推論用的 `.venv/`（~350MB）和 HF 模型轉檔用的 `.venv-convert/`（~2GB）完全分開。轉檔重 deps（PyTorch + transformers）永遠不會污染推論路徑 — 選用功能壞掉也不會拖累必要功能 |
| **自動模型下載** | 模型按需從 Hugging Face Hub 拉，快取於 `~/.cache/huggingface/` |
| **GPU 自動偵測** | `nvidia-smi` 可用就走 CUDA float16，否則 CPU int8 退回 |
| **VAD 前處理** | 預設 `--vad_filter True`，抑制 Whisper 在靜音段的幻覺 |
| **語言預檢** | `detect_language.sh` 用 `tiny` 模型 3 秒 pre-flight 抓語言，agent 在跑 `large-v3-turbo` 前先確認，避免轉錯語言後浪費 10 分鐘 |
| **繁中 / 簡中確認** | 偵測到中文時 agent 會先問繁/簡 — Whisper 預設偏簡，這條規則避開最常見的踩雷 |
| **HF repo 自動轉檔** | 把任意 Hugging Face repo id（例如 `BELLE-2/Belle-whisper-large-v3-zh-punct`）傳給 `--model`，script 會自動跑一次 `ct2-transformers-converter`，結果快取到 `.models/`，之後改用 `--model_directory`。內建捷徑（`tiny` / `large-v3-turbo` …）完全跳過這步 |
| **領域詞彙引導** | SKILL.md 指示 agent 跑之前先蒐集**主題 + 專名**，建構更精確的 `--initial_prompt` 並用 `--hotwords` 加壓必中關鍵字。實證可解 `Vite → Webpack` 這類換 model 也救不回來的踩雷 |
| **多格式輸出** | `txt`、`json`、`srt`、`vtt`、`tsv` 或一次全產（`all`） |
| **字級時間戳** | 選用 `--word-timestamps`，適合卡拉 OK / 精準字幕對齊 |
| **中文 fine-tune** | 一級支援 `BELLE-2/Belle-whisper-large-v3-zh-punct`（繁/簡中含標點） |
| **跨平台** | Windows（CUDA）、macOS Intel（CPU）、macOS Apple Silicon（CPU） |
| **Initial prompt passthrough** | 用 `-- --initial_prompt "..."` 注入領域詞彙，是提升準度最有效的單一參數 |
| **信心度與誠實層** | `scripts/analyze.py` 讀取逐字稿 JSON，回報信心度判定及**低信心度複查清單** — 涵蓋 `avg_logprob` 過低、`no_speech_prob` 過高、`compression_ratio` 異常的片段，以及含有數字、劑量、日期、單位等在醫療或法律音訊中聽錯代價高的內容。SKILL.md 另為敏感錄音（醫療、法律、家庭）加入誠實規則：不確定標記 `〔？〕` 必須保留至每份下游摘要，臨床摘要附加「非醫療建議，請向醫師確認」說明。多數錄音轉錄沒有問題；這層設計是讓你知道哪些地方需要再確認。不需額外下載。 |
| **摘要與筆記** | 不只輸出逐字稿：agent 可將任意逐字稿整理為結構化筆記 — 一般場景（會議、訪談）產出 TL;DR / 重點 / 行動項目（模板 A），醫療 / 法律 / 家庭錄音產出「發生了什麼 / 各方說了什麼（含發言者歸屬） / 藥物・數字・日期」（模板 B）。analyze.py 標記的低信心度項目會進入摘要的 ⚠ 需確認欄，讓你清楚哪些內容需要核實。模板全文見 [`references/summary-templates.md`](references/summary-templates.md)。 |

---

## 信心度與誠實層

多數錄音轉錄沒有問題。信心度與誠實層的作用，是在轉錄有疑慮時誠實告知。

`python3 scripts/analyze.py <transcript>.json` 讀取 faster-whisper JSON 輸出，回報：

- **判定結果**（`ok` / `low_conf` / `loop` / `silent` 之一），總結整體信心度
- **低信心度複查清單** — `avg_logprob` 過低、`no_speech_prob` 過高、`compression_ratio` 異常的片段
- 任何含有**數字、劑量、日期、單位**（如 "10mg"、"2026-01-01"、"3×/day"）的片段 — 醫療或法律錄音中聽錯代價高的內容

SKILL.md 另為敏感錄音（醫療、法律、家庭）加入**誠實規則**：
- 不確定標記 `〔？〕` 必須保留至每份下游摘要，不得靜默刪除
- 記錄、不詮釋：將陳述歸屬給發言者，不加入主觀解讀
- 臨床摘要附加「非醫療建議，請向醫師確認」說明

分析器不需額外下載，主 `.venv` 已具備所有相依套件。

---

## 摘要與筆記

逐字稿本身通常不是最終目的。當你要求「重點」、「摘要」、「會議記錄」、「action items」或「就診重點」，agent 會自動進入摘要流程。

**流程**：轉錄 → 執行 `python3 scripts/analyze.py <json>` 取得低信心度清單 → 依 [`references/summary-templates.md`](references/summary-templates.md) 中的模板撰寫結構化摘要。

兩種模板：

| 模板 | 適用場景 | 主要欄位 |
|------|----------|----------|
| **A — 一般筆記** | 會議、課程、訪談、Podcast | TL;DR · 重點 · 決策 · 行動項目 · 待釐清問題 · ⚠ 需確認 |
| **B — 敏感 / 臨床** | 醫療、法律、家庭錄音 | 發生了什麼 · 各方說了什麼（歸屬發言者）· 藥物 / 數字 / 日期 · 待辦事項 · ⚠ 需向當事方確認 |

**誠實規則全程適用**：analyze.py 所有標記項目都進入 ⚠ 需確認欄（不得靜默刪除）；標記為不確定的數字與日期在摘要中保留 `〔？〕`，不得當成既定事實陳述；模板 B 任何版本（包括寫給家人閱讀的白話版）末尾必須附上「非醫療 / 法律建議」說明。完整模板與注意事項見 [`references/summary-templates.md`](references/summary-templates.md)。

---

## 模型挑選（快速對應）

| 場景 | 推薦模型 |
|------|----------|
| **預設 — 速度精度平衡** | `large-v3-turbo` |
| **繁中 / 簡中含標點** | `BELLE-2/Belle-whisper-large-v3-zh-punct` |
| **純英文（快速）** | `small.en` / `medium.en` |
| **弱機器 / 預覽** | `small` 或 `base` |
| **最高精度** | `large-v3`（最慢） |
| **其他語言** | 從 `large-v3-turbo` + `--language <code>` 開始 — 想找該語言的 fine-tune 見 [`references/models.md`](references/models.md) |

完整指南（各 size、RAM、10+ 語言 fine-tune、挑選 heuristics）見 [`references/models.md`](references/models.md)。

---

## 輸出格式

檔案輸出到輸入檔同目錄（可用 `--output-dir` 覆寫）：

```
meeting.mp3  →  meeting.json   （預設）
                meeting.srt    （加 --output-format srt）
                meeting.txt    （加 --output-format txt）
```

JSON 結構（faster-whisper segments）：

```json
{
  "language": "zh",
  "segments": [
    {
      "start": 0.0,
      "end": 4.32,
      "text": "今天的會議重點是…",
      "words": [{ "start": 0.0, "end": 0.42, "word": "今天" }, ...]
    }
  ]
}
```

---

## 疑難排解

| 症狀 | 解法 |
|------|------|
| `no kernel image is available for execution on the device` | CTranslate2 / CUDA 版本不合。RTX 40 系列需要 CTranslate2 ≥ 4.5 + CUDA 12.4+；RTX 50 系列需 CUDA 12.8+。重裝：`.venv/bin/python -m pip install --force-reinstall ctranslate2` |
| `ffmpeg: command not found` | `brew install ffmpeg`（macOS）或 `winget install Gyan.FFmpeg`（Windows）。沒裝只能處理原生 `.wav` |
| 首次執行很慢 | 一次性下載：`large-v3-turbo` 約 1.6GB。快取於 `~/.cache/huggingface/`，之後全離線 |
| 靜音段出現幻覺句子 | VAD 加嚴：附加 `-- --vad_threshold 0.6` |
| 出現簡中而非繁中（或相反） | 必加 `--language zh` + 用 `-- --initial_prompt "繁體中文，主題：..."` 引導 |

---

## 檔案結構

```
（repo 根目錄）
├── SKILL.md                       # 核心指令（agent entry point）
├── LICENSE                        # MIT
├── README.md                      # 英文版
├── README.zh-TW.md                # 本文件（繁體中文）
├── conftest.py                    # pytest 設定
├── .github/
│   └── workflows/
│       └── ci.yml                 # CI — 每次 push 跑 smoke + analyze 測試
├── scripts/
│   ├── bootstrap.sh               # 建主 .venv（只有 whisper-ctranslate2，~350MB）
│   ├── bootstrap_convert.sh       # 建隔離 .venv-convert（transformers+torch，~2GB，懶建立）
│   ├── detect_language.sh         # 語言 pre-flight 探測（wrapper，跑主 .venv）
│   ├── detect_language.py         # 語言 pre-flight 探測（faster-whisper API）
│   ├── convert_hf_model.py        # HF → CTranslate2 轉檔器（跑在 .venv-convert）
│   ├── transcribe.sh              # 主入口 — 參數解析、GPU 偵測、執行
│   └── analyze.py                 # 信心度判定 + 低信心度複查清單
├── references/
│   ├── models.md                  # 模型挑選指南（按需載入）
│   └── summary-templates.md       # 摘要模板 A（一般）與 B（臨床 / 敏感）
└── tests/
    ├── smoke.sh                   # 端對端 smoke：bootstrap → probe → transcribe
    ├── test_analyze_score.py      # 信心度評分邏輯單元測試
    └── test_analyze_verdict.py    # 判定閾值單元測試
```

首次使用後 skill 還會建立（都被 gitignore）：
- `.venv/` — 主推論 venv
- `.venv-convert/` — 隔離的 HF 轉檔 venv（只有用 HF repo id 當 `--model` 才會建）
- `.models/<sanitized_repo_id>/` — 快取的 CT2 模型

`SKILL.md` 為主指令檔，任何 AI coding agent 皆可載入。

---

## 為什麼選 faster-whisper（以及它輸在哪）

faster-whisper 是 *這個 skill* 的最佳選擇 — 但**不是品質絕對最高的選項**。誠實面對 trade-off：

| | faster-whisper（本 skill） | openai/whisper（Python） | whisper.cpp |
|---|---|---|---|
| HF Hub 自動下載 | ✅ | ✅ | ❌（需手動轉 GGML） |
| 跨平台安裝 | `pip install` | `pip install` | 需編譯 |
| 速度 vs 原版 | **最多快 4 倍** | baseline | 與 faster 相近 |
| Mac Apple Silicon GPU | ❌ CPU only | ❌（MPS 有 bug） | ✅ Metal + CoreML |
| Windows CUDA | ✅ | ✅ | ✅ |
| JSON/SRT/VTT 輸出 | ✅ 原生支援 | ⚠ 基本 | ⚠ 需自寫解析 |
| VAD 內建 | ✅ | ❌ | ❌ |
| **中文句末「。」** | 少（多半只有 `,`） | ✅ 多 | 視版本 |
| **繁中近似詞選字** | 偶爾較差 | 略佳 | 與 faster 相近 |

**本 skill 選 faster-whisper 的理由**：零設定安裝、跨平台 CPU 支援、原生多格式輸出。**輸給 `openai/whisper` 的地方**：句末標點密度與少數選字 — 主要在中文最明顯。Skill 透過下列方式補：

1. **BELLE-2 fine-tune**（首次自動轉檔）— 補回大多數中文標點 / 句意差距
2. **Initial prompt 引導** — 對專名命中率提升
3. **VAD threshold 調整** — `-- --vad_threshold 0.6` 加嚴切段

若你要純 `openai/whisper` 等級的中文逐字稿、且不在意 2-4 倍時間，請直接跑 `openai-whisper` — 本 skill 是有意識地往 faster-whisper 那條 ergonomics 曲線設計。

---

## 授權

MIT — 詳見 [LICENSE](LICENSE) 檔案。

---

**維護者：** [@kevin-kuantso](https://github.com/kevin-kuantso)
