import analyze

def seg(start, end, text, lp, ns, cr):
    return {"start": start, "end": end, "text": text,
            "avg_logprob": lp, "no_speech_prob": ns,
            "compression_ratio": cr, "temperature": 0.0}

def test_verdict_ok():
    segs = [seg(0, 5, "正常內容一", -0.3, 0.1, 1.3), seg(5, 10, "正常內容二", -0.4, 0.1, 1.5)]
    assert analyze.classify_verdict(segs, {"duration": 10, "snr_db": 30}) == "ok"

def test_verdict_loop_on_duplicate_lines():
    segs = [seg(i, i + 1, "我們要做出一件很重要的事", -0.5, 0.2, 3.0) for i in range(10)]
    assert analyze.classify_verdict(segs, {"duration": 10, "snr_db": 30}) == "loop"

def test_verdict_silent_with_measure():
    segs = [seg(0, 5, "嗯", -0.8, 0.9, 1.2)]
    assert analyze.classify_verdict(segs, {"duration": 5, "snr_db": 3}) == "silent"

def test_verdict_silent_uncertain_without_measure():
    segs = [seg(0, 5, "嗯", -0.8, 0.9, 1.2)]
    assert analyze.classify_verdict(segs, None) == "silent_uncertain"

def test_verdict_low_conf():
    segs = [seg(0, 10, "聽不太清楚的內容", -1.5, 0.2, 1.6)]
    assert analyze.classify_verdict(segs, {"duration": 10, "snr_db": 30}) == "low_conf"

def test_extract_low_confidence_flags_and_medical():
    segs = [
        seg(0, 2, "正常清楚", -0.2, 0.1, 1.3),       # clean -> not flagged
        seg(2, 4, "可能聽錯", -1.4, 0.1, 1.3),       # low logprob
        seg(4, 6, "每天吃50mg", -0.2, 0.1, 1.3),     # medical specific despite good logprob
    ]
    out = analyze.extract_low_confidence(segs)
    texts = [o["text"] for o in out]
    assert "正常清楚" not in texts
    assert "可能聽錯" in texts
    assert "每天吃50mg" in texts
    med = next(o for o in out if o["text"] == "每天吃50mg")
    assert "number_date_unit" in med["reasons"]

def test_analyze_returns_bundle():
    segs = [seg(0, 5, "正常內容", -0.3, 0.1, 1.3)]
    r = analyze.analyze({"segments": segs}, {"duration": 5, "snr_db": 30})
    assert set(r.keys()) == {"verdict", "score", "low_confidence"}
    assert r["verdict"] == "ok"
