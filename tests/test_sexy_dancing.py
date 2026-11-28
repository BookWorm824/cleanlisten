"""Sexy dancing is a sexual reference, not immodest clothing, in CleanListen and CleanRead (the
owner, 2026-11-27: "have sexy dancing under sexual reference instead of immodesty", as CleanView
1.18.175). Immodest clothing is clothes only."""
import cleanlisten as E
import cleanlisten_claude as CC
import cleanread as CR
import filters


def _labels():
    return {k: label for _, _, items in filters.SECTIONS for k, label, *_ in items}


def test_the_boxes_say_so():
    labels = _labels()
    assert labels["refs"] == "Sexual references and innuendo  (sexy dancing too)"
    assert labels["immodest"] == "Immodest clothing  (swimsuits, underwear)"


def test_the_ai_is_told():
    assert "sexy dancing" in E.AI_TYPES["ref"] and "twerking" in E.AI_TYPES["ref"]
    assert "not this" in E.AI_TYPES["immodest"]
    assert "sexy dancing" in CC.KIND_RULES["ref"] and "twerking" in CC.KIND_RULES["ref"]
    assert "Sexy dancing is not this: it is a sexual reference." in CC.KIND_RULES["immodest"]


def test_dancing_doesnt_let_an_immodest_suggestion_through():
    gate = E._word_gate("immodest")
    assert not gate([_words("They were dancing all night")])
    assert gate([_words("She was in her swimsuit")])


def _words(text):
    return [w.strip('.,!?"') for w in text.lower().split()]


def test_cleanread_strippers_and_lap_dances_are_sexual_references_not_clothes():
    for line in ("She worked as a stripper downtown.", "He paid for a lap dance.",
                 "She did a pole dance on the stage.", "They watched a striptease.",
                 "The girls started twerking."):
        w = _words(line)
        assert not CR.IMMODEST(w), line
        assert CR._ref_hit(w), line


def test_cleanread_clothes_are_still_immodest():
    assert CR.IMMODEST(_words("She came down in her underwear."))
    assert CR.IMMODEST(_words("She wore a tiny bikini."))


def test_ordinary_dancing_is_nothing():
    w = _words("They danced at the wedding.")
    assert not CR.IMMODEST(w) and not CR._ref_hit(w)
    assert not E.find_language(_words("The children were dancing in the rain"), ["sexual"])


def test_twerk_is_a_sexual_word():
    assert E.find_language(_words("she started twerking"), ["sexual"])
