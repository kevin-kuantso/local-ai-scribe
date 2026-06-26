import analyze

def seg(start, end, text, lp, ns, cr, temp=0.0):
    return {"start": start, "end": end, "text": text,
            "avg_logprob": lp, "no_speech_prob": ns,
            "compression_ratio": cr, "temperature": temp}

def test_clamp():
    assert analyze.clamp(1.5, 0, 1) == 1.0
    assert analyze.clamp(-0.2, 0, 1) == 0.0
    assert analyze.clamp(0.4, 0, 1) == 0.4

def test_bigram_repeat_ratio_high_for_loop():
    looped = "我們要做出一件很重要的事" * 10
    clean = "今天天氣很好我們去爬山然後吃飯"
    assert analyze.char_bigram_repeat_ratio(looped) > 0.6
    assert analyze.char_bigram_repeat_ratio(clean) < 0.3

def test_health_score_good_vs_gutted():
    good = [seg(0, 20, "正常的醫病對話內容很豐富而且不重複", -0.3, 0.05, 1.4)]
    # gutted: same audio length implied 20s but only 1s of speech => yield penalty
    gutted = [seg(0, 1, "嗯", -0.3, 0.05, 1.4)]
    assert analyze.health_score(good, 20.0) > analyze.health_score(gutted, 20.0)

def test_health_score_zero_on_empty():
    assert analyze.health_score([], 20.0) == 0.0
