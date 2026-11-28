"""'(Lie back and) think of England' and 'VD' / 'V.D.' (Valentine's Day joked about as the
disease) are sexual words, from CleanView 1.18.176 (The Resident S2E14)."""
import pytest

import cleanlisten as E
import cleanread as R


def w(s):
    return [E.norm(t) for t in s.split() if E.norm(t)]


@pytest.mark.parametrize("line", ["Just lie back and think of England.", "She thinks of England.",
                                  "Happy V.D., honey.", "Happy VD to you.", "happy v d honey"])
def test_the_jokes_are_sexual(line):
    assert E.find_language(w(line), ["sexual"])
    assert R._ref_hit(w(line))


@pytest.mark.parametrize("line", ["Vitamin D is good for you.", "He took the V train.",
                                  "England is lovely in spring.", "I thought of England often."])
def test_innocent_lines_arent(line):
    assert not E.find_language(w(line), ["sexual"])


def test_an_older_book_keeps_a_homesick_thought():
    line = w("I was thinking of England and home.")
    assert not R._ref_hit(line, True)
    assert R._ref_hit(w("Lie back and think of England."), True)
