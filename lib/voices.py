# The voice library's Python part, run by vtt-transcribe.sh with WhisperX's Python:
#
#   python -P lib/voices.py voiceprints WHISPERX.json AUDIO OUT.json
#
# voiceprints reads the JSON that WhisperX writes with --diarize --speaker_embeddings and writes
# the voiceprints of its speakers to OUT.json, in this format (version 1):
#
#   {"version": 1,
#    "recording": "sha256:<hex>",                  the SHA-256 of the audio file's contents
#    "speakers": {"SPEAKER_00": {"seconds": 184.5, "vector": [256 numbers]}, ...}}
#
# seconds is the sum of end - start over the speaker's segments. A speaker without a usable
# vector (not 256 finite numbers, or all zero) is left out, with a warning. It exits 1, and
# writes nothing, when no speaker has one or the file cannot be read. Warnings and errors go to
# stderr, 1 per line, for the script to pass on. The file is written with mode 600: it holds
# voiceprints, which are biometric data.
#
#   python -P lib/voices.py match VOICEPRINTS.json LIBRARY.json OUT_GUESSES.json
#
# match compares the speakers of a recording (the voiceprints.json that voiceprints wrote) with
# the voice library and writes the names it would pre-fill to OUT, in this format (version 1):
#
#   {"version": 1,
#    "recording": "sha256:<hex>",
#    "guesses": {"SPEAKER_00": {"name": "Ann", "score": 0.84}, ...}}     only labels with a guess
#
# A label in a near tie has no guess, but a hint, in an extra key "ties" that is there only when
# some label has one: {"SPEAKER_01": [["Ann", 0.62], ["Bob", 0.58]]}, the better one first.
#
# The rules are in docs/voice-library-plan.md, "Matching"; decide() below holds them. A missing
# library is an empty one. A library that cannot be read, has the wrong shape or is a broken
# symlink gives 1 warning on stderr naming the file and no guesses, exit 0. A voiceprint in it
# that is invalid is skipped, with 1 warning for all of them. match never writes to the library.
# It exits 1, and writes nothing, when VOICEPRINTS cannot be used. Warnings and errors go to
# stderr, 1 per line. OUT is written with mode 600, as above.
#
#   python -P lib/voices.py guess-lines GUESSES.json
#
# guess-lines prints the guesses of a guesses.json for speakers.txt, 1 line per guess, sorted by
# speaker number: N, a tab, the name, a tab, the score with 2 decimals. A tie is 1 line too, with
# both names and both scores joined by |: "2<TAB>Ann|Bob<TAB>0.62|0.58". N is the label's number
# plus 1, so SPEAKER_00 is speaker 1. A guess that speakers.txt cannot hold (a label that is not
# SPEAKER_NN, a name with a control character or a |, with spaces around it or starting with =) is left
# out, with a warning on stderr. It exits 1 when GUESSES.json cannot be used.
#
#   python -P lib/voices.py learn VOICEPRINTS.json GUESSES.json STATES.tsv LIBRARY.json
#
# learn updates the voice library with the speakers of 1 recording, as a merge named them.
# STATES has 1 line per speaker: the label, a tab, the state (named, uncertain, unknown, blank or
# choice), a tab and the name as merge resolved it, so =N already has its target's name. GUESSES
# may be missing. The rules are in docs/voice-library-plan.md, "Merge, and noticing edits";
# learn() below holds them: every voiceprint of this recording leaves the library, then each
# named speaker with at least S seconds gets 1 under its name, at most CAP per person. When that
# changes the library, it prints on stdout what it learned, "Learned: 2 voices (Ann, Bob)", for a
# guess the user replaced "Corrected: speaker 3 was guessed Ann, named Bob", and for a
# voiceprint that no name keeps "Removed from the library: speaker 2 (Bob)". The library is
# written atomically, mode 600 in a directory of mode 700, under an exclusive lock on
# LIBRARY.lock, and only when it changes.
# A LIBRARY that is a symlink is written where it points, with the lock next to that file; the
# mode 700 is then that of the directory that holds the link, not of the one it points into.
# It exits 1, prints "nothing learned: <why>" on stderr and leaves the library as it was when
# VOICEPRINTS or the library cannot be used. A person or voiceprint in the library that it
# cannot read is kept as it is.
#
#   python -P lib/voices.py list LIBRARY
#   python -P lib/voices.py rename OLD NEW LIBRARY
#   python -P lib/voices.py forget REGEX LIBRARY
#   python -P lib/voices.py trim LIBRARY
#
# The commands of --voices, see docs/voice-library-plan.md, "Managing the library". list prints
# each person, by name, as "Ann: 2 voiceprints, newest added 2026-12-08", or "The voice library
# is empty: LIBRARY". rename gives the person OLD, matched exactly, the name NEW; if NEW is in the
# library, OLD's voiceprints join NEW's, at most CAP, the oldest dropped as learn drops them.
# forget removes every person whose whole name REGEX, a Python regular expression, matches, and
# prints each one. trim keeps the newest voiceprint of each person, by "added", on the same day
# the later in the list. The script has checked NEW against the name rules of speakers.txt. They
# write the library as learn does, under the lock and only when it changes, and print what they
# did on stdout. A library that cannot be used, an OLD that is not in it, a REGEX that matches
# nobody or is not valid: exit 1, the reason on stderr, the library as it was.
#
# The file imports only the standard library, so -P keeps this directory off sys.path.

import datetime
import fcntl
import hashlib
import json
import math
import os
import re
import signal
import sys

DIM = 256
VERSION = 1

# Matching thresholds, set by the phase 0 result in docs/voice-library-plan.md (2026-12-09).
T = 0.6         # the lowest cosine similarity that counts as the same voice
S = 10.0        # the minimum seconds of speech of a speaker to be matched
MARGIN = 0.05   # 2 candidates for 1 speaker within this of each other: no guess
CAP = 10        # the most voiceprints a person keeps; learning drops the oldest


def is_number(x):
    if not isinstance(x, (int, float)) or isinstance(x, bool):
        return False
    try:
        return math.isfinite(x)
    except OverflowError:   # an integer too big for a float
        return False


def usable_vector(vec):
    if not isinstance(vec, list) or len(vec) != DIM or not all(is_number(x) for x in vec):
        return False
    try:
        return math.hypot(*vec) > 0
    except OverflowError:
        return False


def speech_seconds(data, warn):
    """Seconds of speech per label: the sum of end - start over the segments."""
    seconds = {}
    segments = data.get("segments", [])
    bad = not isinstance(segments, list)
    for seg in [] if bad else segments:
        if not isinstance(seg, dict):
            bad = True
            continue
        label, start, end = seg.get("speaker"), seg.get("start"), seg.get("end")
        if label is None or start is None or end is None:
            continue   # speech WhisperX gave no speaker or no times: normal, not counted
        if not (isinstance(label, str) and is_number(start) and is_number(end) and end >= start):
            bad = True
            continue
        seconds[label] = seconds.get(label, 0.0) + end - start
    if bad:
        warn("some segments are not speaker/start/end entries, or end before start, and are not counted")
    return seconds


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return "sha256:" + h.hexdigest()


def write_json(path, obj):
    """Write obj to path atomically, mode 600. Returns None, or the reason it failed.

    The temporary file path.tmp is made new: a stale one, such as a link that a killed run or
    someone else left there, is removed first, and the open refuses to follow or reuse any file.
    """
    tmp = path + ".tmp"
    made = False
    try:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        made = True
        with os.fdopen(fd, "w") as f:
            json.dump(obj, f, allow_nan=False)
            f.write("\n")
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
        made = False
    except (OSError, ValueError) as e:   # ValueError: a NaN or Infinity, which JSON cannot hold
        return f"cannot write {path}: {e}"
    finally:
        if made:
            try:
                os.unlink(tmp)
            except OSError:
                pass
    return None


def voiceprints(json_path, audio_path, out_path):
    """Write OUT from the JSON. Returns None, or the reason nothing was written."""
    notes = []
    try:
        with open(json_path) as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        return f"cannot read WhisperX's JSON {json_path}: {e}"
    if not isinstance(data, dict) or not isinstance(data.get("speaker_embeddings"), dict):
        return "WhisperX's JSON has no speaker_embeddings"
    seconds = speech_seconds(data, notes.append)
    speakers = {}
    for label, vec in data["speaker_embeddings"].items():
        if not usable_vector(vec):
            notes.append(f"{label} has no usable {DIM}-number vector, so it has no voiceprint")
            continue
        speakers[label] = {"seconds": round(seconds.get(label, 0.0), 3), "vector": [float(x) for x in vec]}
    for note in notes:
        print(note, file=sys.stderr)
    if not speakers:
        return "WhisperX's JSON has no usable voiceprint"
    try:
        recording = sha256_of(audio_path)
    except OSError as e:
        return f"cannot read {audio_path}: {e}"
    return write_json(out_path, {"version": VERSION, "recording": recording, "speakers": speakers})


def cosine(a, b):
    """Cosine similarity, rounded to 4 decimals so a score on a threshold compares exactly."""
    return round(sum(x * y for x, y in zip(a, b)) / (math.hypot(*a) * math.hypot(*b)), 4)


def decide(speakers, people, recording):
    """The names to pre-fill: ({label: (name, score)}, {label: [(name, score), (name, score)]}).

    The 1st dict has the labels with a guess. The 2nd has the labels in a near tie: the 2 best
    people are within MARGIN of each other, the best has at least T, and nobody else is within
    MARGIN of the best. Such a label takes no name in the 1st dict, and the 2 people are only a hint.

    speakers: {label: (seconds, vector)} of the recording being matched.
    people: {name: [(source recording id, vector), ...]}, the library.
    recording: id of the recording being matched; its own voiceprints in the library are ignored.

    A speaker with at least S seconds scores each person as the highest cosine between its
    vector and any of the person's voiceprints. A speaker whose 2 best people are within MARGIN
    of each other gets no guess, even when the 2nd is below T. Else its best person, if that
    scores at least T, is its candidate. The names are then given from the highest score down,
    each person at most once. A speaker whose best person went to another speaker gets no guess,
    not its 2nd best: 1 person split into 2 labels is common, and the 2nd best would name, and
    the merge then teach, the wrong person.
    """
    pairs = []   # (score, label, name): the best person of each speaker that passed the margin rule
    ties = {}
    for label, (seconds, vector) in speakers.items():
        if seconds < S:
            continue
        scores = []
        for name, prints in people.items():
            own = [cosine(vector, v) for source, v in prints if source != recording]
            if own:
                scores.append((max(own), name))
        scores.sort(key=lambda sn: (-sn[0], sn[1]))
        # The margin counts every person, also one below T: a guess at 0.62 next to someone
        # at 0.58 is a coin toss, and a blank line costs less than a wrong name.
        if len(scores) > 1 and round(scores[0][0] - scores[1][0], 4) <= MARGIN:
            # A hint only when the best is a real match and exactly 2 people are that close.
            if scores[0][0] >= T and not (len(scores) > 2 and round(scores[0][0] - scores[2][0], 4) <= MARGIN):
                ties[label] = scores[:2]
            continue
        if scores and scores[0][0] >= T:
            pairs.append((scores[0][0], label, scores[0][1]))
    guesses = {}
    taken = set()
    for score, label, name in sorted(pairs, key=lambda p: (-p[0], p[1], p[2])):
        if name not in taken:
            guesses[label] = (name, score)
            taken.add(name)
    return guesses, ties


def broken_symlink(path):
    """True for a symlink whose target does not exist: writing there would make a new library."""
    return os.path.lexists(path) and not os.path.exists(path)


def load_library(path):
    """The library file's data, or the reason it cannot be used. A missing file is an empty library."""
    try:
        with open(path) as f:
            data = json.load(f)
    except FileNotFoundError:
        if broken_symlink(path):
            return None, "broken symlink"
        return {"version": VERSION, "people": []}, None
    except (OSError, ValueError) as e:
        return None, str(e)
    if not isinstance(data, dict) or data.get("version") != VERSION or not isinstance(data.get("people"), list):
        return None, f"not a version {VERSION} library"
    return data, None


def person_name(person):
    """The name of a library person entry, or None when it is not one this file can use."""
    name = person.get("name") if isinstance(person, dict) else None
    prints = person.get("voiceprints") if isinstance(person, dict) else None
    return name if isinstance(name, str) and name.strip() and isinstance(prints, list) else None


def source_of(vp):
    """The (recording, label) of a library voiceprint, or None when either is not a string."""
    source = vp.get("source") if isinstance(vp, dict) else None
    recording, label = (source.get("recording"), source.get("label")) if isinstance(source, dict) else (None, None)
    return (recording, label) if isinstance(recording, str) and isinstance(label, str) else None


def usable_voiceprint(vp):
    return source_of(vp) is not None and usable_vector(vp.get("vector"))


def read_library(path, warn):
    """The library as {name: [(source recording, vector), ...]}.

    A missing file is an empty library. A file that cannot be read or has the wrong shape gives 1
    warning and an empty library. An invalid voiceprint is skipped, with 1 warning in all.
    """
    data, reason = load_library(path)
    if reason:
        warn(f"cannot use the voice library {path}, so there are no guesses: {reason}")
        return {}
    people = {}
    skipped = 0
    for person in data["people"]:
        name = person_name(person)
        if name is None:
            skipped += 1
            continue
        for vp in person["voiceprints"]:
            if not usable_voiceprint(vp):
                skipped += 1
                continue
            people.setdefault(name, []).append((source_of(vp)[0], [float(x) for x in vp["vector"]]))
    if skipped:
        warn(f"the voice library {path} has {skipped} invalid entries, which are skipped")
    return people


def read_speakers(path, use="matched"):
    """The recording id and {label: (seconds, vector)} of a voiceprints.json, or the reason it is unusable."""
    try:
        with open(path) as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        return None, None, f"cannot read {path}: {e}"
    if (not isinstance(data, dict) or data.get("version") != VERSION or not isinstance(data.get("recording"), str)
            or not isinstance(data.get("speakers"), dict)):
        return None, None, f"{path} is not a version {VERSION} voiceprints file"
    speakers = {}
    for label, sp in data["speakers"].items():
        seconds = sp.get("seconds") if isinstance(sp, dict) else None
        vector = sp.get("vector") if isinstance(sp, dict) else None
        if not is_number(seconds) or seconds < 0 or not usable_vector(vector):
            print(f"{label} in {path} has no usable seconds and vector, so it is not {use}", file=sys.stderr)
            continue
        speakers[label] = (seconds, [float(x) for x in vector])
    return data["recording"], speakers, None


def match(voiceprints_path, library_path, out_path):
    """Write the guesses to OUT. Returns None, or the reason nothing was written."""
    recording, speakers, reason = read_speakers(voiceprints_path)
    if reason:
        return reason
    people = read_library(library_path, lambda msg: print(msg, file=sys.stderr))
    decided, ties = decide(speakers, people, recording)
    out = {"version": VERSION, "recording": recording,
           "guesses": {label: {"name": name, "score": score} for label, (name, score) in decided.items()}}
    if ties:
        out["ties"] = {label: [[name, score] for score, name in pair] for label, pair in ties.items()}
    return write_json(out_path, out)


def guess_lines(path, warn):
    """The lines "N<TAB>name<TAB>score" of a guesses.json, or the reason it is unusable."""
    def holds(label, name, score):
        """The speaker number of a guess that speakers.txt can hold, else None, with a warning."""
        m = re.fullmatch(r"SPEAKER_([0-9]{1,9})", label)
        if not m or not isinstance(name, str) or not is_number(score):
            warn(f"the guess for {label} in {path} is not usable and is left out")
        elif (name != name.strip() or name.startswith("=") or "|" in name
              or any(ord(c) < 32 or ord(c) == 127 for c in name)):
            warn(f"the guess for {label} in {path} is not a name that speakers.txt can hold and is left out")
        else:
            return int(m.group(1)) + 1
        return None

    try:
        with open(path) as f:
            data = json.load(f)
        found = {}
        for label, g in data["guesses"].items():
            n = holds(label, g["name"], g["score"])
            if n:
                found[n] = f"{g['name']}\t{g['score']:.2f}"
        for label, pair in data.get("ties", {}).items():
            (name1, score1), (name2, score2) = pair
            n = holds(label, name1, score1)
            if n and holds(label, name2, score2) and n not in found:
                found[n] = f"{name1}|{name2}\t{score1:.2f}|{score2:.2f}"
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
        return None, f"cannot read {path}: {e}"
    return [f"{n}\t{found[n]}" for n in sorted(found)], None


def added_of(vp):
    """The "added" date of a voiceprint, "" when it has none, so it sorts as the oldest."""
    added = vp.get("added")
    return added if isinstance(added, str) else ""


def capped(prints, recording):
    """prints with usable voiceprints dropped until CAP remain.

    Those of other recordings go first: the oldest by "added", on the same day the earlier in
    the list. This recording's own, which the merge just named, go last: the one with the
    fewest seconds first, then the highest label. Which of them stay so depends on the
    recording alone, not on when each was added, and the same merge twice keeps the same ones.
    A voiceprint that is not usable never counts and stays. recording None: all are of others.
    """
    usable = [i for i, vp in enumerate(prints) if usable_voiceprint(vp)]
    if len(usable) <= CAP:
        return prints
    others = sorted((i for i in usable if source_of(prints[i])[0] != recording), key=lambda i: (added_of(prints[i]), i))
    best_own = sorted((i for i in usable if source_of(prints[i])[0] == recording),
                      key=lambda i: (-prints[i]["seconds"], label_order(source_of(prints[i])[1])))
    drop = set((others + best_own[::-1])[:len(usable) - CAP])
    return [vp for i, vp in enumerate(prints) if i not in drop]


def learn(data, recording, speakers, states, guesses, today):
    """The library after a merge of 1 recording: (new data, learned, corrections).

    data: the library (load_library), which is not changed. recording: the recording's id.
    speakers: {label: (seconds, vector)} of the recording. states: [(label, state, name)] as
    merge resolved them. guesses: {label: name} that extract filled in. today: the "added" date
    of a new voiceprint.

    Every voiceprint of this recording leaves the library, then each speaker whose state is
    named and that has at least S seconds gets 1 under its name, matched exactly: learned is
    [(label, name)]. So a 2nd merge moves a corrected voiceprint, and the same merge twice gives
    the same library: a voiceprint that stays with its person keeps its place and its "added".
    A person left without voiceprints by this goes, and a new name is a new person at the end.
    corrections is [(label, guessed name, name)] for the learned speakers whose guess the user
    replaced. A person entry that person_name() cannot read is kept as it is.
    """
    learned = [(label, name) for label, state, name in states
               if state == "named" and label in speakers and speakers[label][0] >= S]
    want = dict(learned)
    people, lost, kept = [], set(), set()
    for person in data["people"]:
        name = person_name(person)
        if name is None:
            people.append(person)
            continue
        prints = []
        for vp in person["voiceprints"]:
            source = source_of(vp)
            if source is None or source[0] != recording:
                prints.append(vp)
            elif want.get(source[1]) == name and source[1] not in kept:
                kept.add(source[1])
                seconds, vector = speakers[source[1]]
                prints.append({**vp, "seconds": seconds, "vector": vector})
            else:
                lost.add(len(people))
        people.append({**person, "voiceprints": prints})
    first = {}
    for i, person in enumerate(people):
        name = person_name(person)
        if name is not None:
            first.setdefault(name, i)
    gained = set()
    for label, name in learned:
        if label in kept:
            continue
        if name not in first:
            first[name] = len(people)
            people.append({"name": name, "voiceprints": []})
        seconds, vector = speakers[label]
        people[first[name]]["voiceprints"].append(
            {"source": {"recording": recording, "label": label}, "added": today, "seconds": seconds, "vector": vector})
        gained.add(first[name])
    for i in gained:
        people[i]["voiceprints"] = capped(people[i]["voiceprints"], recording)
    people = [person for i, person in enumerate(people) if i not in lost or person["voiceprints"]]
    corrections = [(label, guesses[label], name) for label, name in learned
                   if label in guesses and guesses[label] != name]
    return {**data, "people": people}, learned, corrections


def read_states(path):
    """[(label, state, name)] of a STATES.tsv."""
    with open(path, encoding="utf-8", errors="replace") as f:
        return [tuple(line.rstrip("\n").split("\t", 2)) for line in f if line.count("\t") >= 2]


def read_guesses(path, warn):
    """{label: name} of a guesses.json. A missing file has none."""
    try:
        with open(path) as f:
            data = json.load(f)
        return {label: g["name"] for label, g in data["guesses"].items() if isinstance(g["name"], str)}
    except FileNotFoundError:
        return {}
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
        warn(f"cannot read {path}, so no correction is reported: {e}")
        return {}


def speaker_of(label):
    m = re.fullmatch(r"SPEAKER_([0-9]{1,9})", label)
    return f"speaker {int(m.group(1)) + 1}" if m else label


def label_order(label):
    """Sorts labels by speaker number, so SPEAKER_100 comes after SPEAKER_99."""
    m = re.fullmatch(r"SPEAKER_([0-9]{1,9})", label)
    return (int(m.group(1)) if m else math.inf, label)


def labels_in(data, recording):
    """{label: name} of the voiceprints of recording in a library."""
    found = {}
    for person in data["people"]:
        name = person_name(person)
        for vp in person["voiceprints"] if name is not None else []:
            source = source_of(vp)
            if source is not None and source[0] == recording:
                found[source[1]] = name
    return found


def report(old, new, recording, learned, corrections):
    """The lines that say how a merge changed the library from old to new.

    "Learned:" has the learned speakers that new holds, "Not kept:" those the cap left out,
    "Corrected:" the corrections, and "Removed from the library:" each voiceprint of this
    recording that was in old and that no name keeps now.
    """
    def voices(pairs):
        names = ", ".join(dict.fromkeys(name for _, name in pairs))
        return f"{len(pairs)} voice{'s' if len(pairs) > 1 else ''} ({names})"

    after = labels_in(new, recording)
    stored = [(label, name) for label, name in learned if after.get(label) == name]
    left_out = [(label, name) for label, name in learned if after.get(label) != name]
    named = dict(learned)
    removed = sorted(((label, name) for label, name in labels_in(old, recording).items() if label not in named),
                     key=lambda pair: label_order(pair[0]))
    lines = []
    if stored:
        lines.append("Learned: " + voices(stored))
    if left_out:
        lines.append(f"Not kept: {voices(left_out)}, as a person keeps at most {CAP}")
    if corrections:
        lines.append("Corrected: " + "; ".join(f"{speaker_of(label)} was guessed {guessed}, named {name}"
                                               for label, guessed, name in corrections))
    if removed:
        lines.append("Removed from the library: " + "; ".join(f"{speaker_of(label)} ({name})" for label, name in removed))
    return lines


class Refused(Exception):
    """A change that update_library does not make, with the reason."""


def update_library(library_path, change):
    """Apply change to the library and write the result. Returns (change's result, None), or
    (None, the reason the library stays as it was).

    change(data) returns (new data, result), or raises Refused. Without a library file it runs on an
    empty library first, and when that changes nothing it is the answer and nothing is made, the
    directory neither. Else it runs under an exclusive lock on LIBRARY.lock, held from the read to
    the rename, so 2 changes at once cannot lose each other's. The library is written atomically,
    mode 600 in a directory of mode 700, and only when it changes. A LIBRARY that is a symlink is
    written where it points, with the lock next to that file. The mode 700 is then that of the
    directory that holds the link: the directory it points into is the user's choice, and stays
    as it is.
    """
    if broken_symlink(library_path):
        return None, f"cannot use the voice library {library_path}: broken symlink"
    try:
        if not os.path.lexists(library_path):
            empty = {"version": VERSION, "people": []}
            new, result = change(empty)
            if new == empty:
                return result, None
        directory = os.path.dirname(library_path) or "."
        try:
            os.makedirs(directory, mode=0o700, exist_ok=True)
            os.chmod(directory, 0o700)   # it holds voiceprints, which are biometric data
            # A symlinked library is written where it points, so the link stays a link and the
            # lock is the same for every link to it.
            real = os.path.realpath(library_path)
            lock = os.open(real + ".lock", os.O_RDWR | os.O_CREAT, 0o600)
        except OSError as e:
            return None, f"cannot use the directory of the voice library, {directory}: {e}"
        try:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX)
            except OSError as e:   # a file system without locks
                return None, f"cannot lock {real}.lock: {e}"
            data, reason = load_library(real)
            if reason:
                return None, f"cannot use the voice library {library_path}: {reason}"
            new, result = change(data)
            if new != data:
                reason = write_json(real, new)
                if reason:
                    return None, reason
        finally:
            os.close(lock)
    except Refused as e:
        return None, str(e)
    return result, None


def learn_files(voiceprints_path, guesses_path, states_path, library_path, warn):
    """Learn into the library. Returns (the report lines, None), or (None, why nothing was learned)."""
    recording, speakers, reason = read_speakers(voiceprints_path, "learned")
    if reason:
        return None, reason
    try:
        states = read_states(states_path)
    except OSError as e:
        return None, f"cannot read {states_path}: {e}"
    guesses = read_guesses(guesses_path, warn)
    today = datetime.date.today().isoformat()

    def change(data):
        new, learned, corrections = learn(data, recording, speakers, states, guesses, today)
        # The same merge again changes nothing, and has nothing to report.
        return new, report(data, new, recording, learned, corrections) if new != data else []
    return update_library(library_path, change)


def count(n, what):
    return f"{n} {what}{'' if n == 1 else 's'}"


def by_name(names):
    """Names in the order list shows them: case ignored, then exactly."""
    return sorted(names, key=lambda name: (name.casefold(), name))


def voiceprints_by_name(data):
    """{name: the usable voiceprints of every person entry of that name}, and the number of
    person and voiceprint entries that are not usable."""
    people, skipped = {}, 0
    for person in data["people"]:
        name = person_name(person)
        if name is None:
            skipped += 1
            continue
        prints = people.setdefault(name, [])
        for vp in person["voiceprints"]:
            if usable_voiceprint(vp):
                prints.append(vp)
            else:
                skipped += 1
    return people, skipped


def list_library(path, warn):
    """The lines of list, or (None, the reason the library cannot be used)."""
    data, reason = load_library(path)
    if reason:
        return None, f"cannot use the voice library {path}: {reason}"
    people, skipped = voiceprints_by_name(data)
    if skipped:
        warn(f"the voice library {path} has {skipped} invalid entries, which are not listed")
    lines = []
    for name in by_name(people):
        dates = [added_of(vp) for vp in people[name] if added_of(vp)]
        lines.append(f"{name}: {count(len(people[name]), 'voiceprint')}" + (f", newest added {max(dates)}" if dates else ""))
    return lines or [f"The voice library is empty: {path}"], None


def rename(data, old, new):
    """The library with the person old named new: (new data, the report lines).

    Every person entry named old or new becomes 1 entry named new, in the place of the 1st entry
    named new, else of old: new's voiceprints, then old's. Joined, it keeps at most CAP, the oldest
    dropped as capped() drops another recording's.
    """
    named = {i: person_name(p) for i, p in enumerate(data["people"]) if person_name(p) in (old, new)}
    olds = [i for i, name in named.items() if name == old]
    news = [i for i, name in named.items() if name == new]
    if not olds:
        raise Refused(f'nobody in the voice library is called "{old}"; see --voices list')
    if old == new:
        raise Refused(f'"{old}" is already called "{new}"')
    target = (news or olds)[0]
    prints = [vp for i in news + olds for vp in data["people"][i]["voiceprints"]]
    if len(news) + len(olds) > 1:
        prints = capped(prints, None)
    people = [{**p, "name": new, "voiceprints": prints} if i == target else p
              for i, p in enumerate(data["people"]) if i == target or i not in named]
    lines = [f"Renamed: {old} to {new}"]
    if news:
        total = sum(len(data["people"][i]["voiceprints"]) for i in news + olds)
        lines[0] += f", who has {count(sum(usable_voiceprint(vp) for vp in prints), 'voiceprint')} now"
        if total > len(prints):
            lines.append(f"Not kept: {count(total - len(prints), 'voiceprint')}, the oldest, as a person keeps at most {CAP}")
    return {**data, "people": people}, lines


def forget(data, pattern):
    """The library without the people whose whole name pattern matches: (new data, the report lines)."""
    try:
        regex = re.compile(pattern)
    except re.error as e:
        raise Refused(f'"{pattern}" is not a valid regular expression: {e}')
    gone = {i for i, p in enumerate(data["people"]) if person_name(p) is not None and regex.fullmatch(person_name(p))}
    if not gone:
        raise Refused(f'no name in the voice library matches "{pattern}" as a whole; see --voices list')
    people, _ = voiceprints_by_name({"people": [data["people"][i] for i in gone]})
    lines = [f"Forgot: {name} ({count(len(people[name]), 'voiceprint')})" for name in by_name(people)]
    return {**data, "people": [p for i, p in enumerate(data["people"]) if i not in gone]}, lines


def trim(data):
    """The library with only the newest voiceprint of each person: (new data, the report lines).

    Newest is by "added", on the same day the later in the list. A voiceprint that is not usable
    stays, as it does not count, and so does a person entry that person_name() cannot read.
    """
    people, removed = [], 0
    for person in data["people"]:
        prints = person["voiceprints"] if person_name(person) is not None else []
        usable = [i for i, vp in enumerate(prints) if usable_voiceprint(vp)]
        if len(usable) > 1:
            newest = max(usable, key=lambda i: (added_of(prints[i]), i))
            removed += len(usable) - 1
            person = {**person, "voiceprints": [vp for i, vp in enumerate(prints) if i == newest or i not in usable]}
        people.append(person)
    if not removed:
        return data, ["Nothing to trim: nobody has more than 1 voiceprint"]
    return {**data, "people": people}, [f"Trimmed: {count(removed, 'voiceprint')} removed; each person keeps only the newest"]


def main(argv):
    if argv[1:2] in (["learn"], ["rename"], ["forget"], ["trim"]):
        # A signal ends a write through the finally clauses, which remove the temporary file:
        # the library is then the old one or, once renamed, the new one.
        for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(s, lambda n, _: sys.exit(128 + n))
    warn = lambda msg: print(msg, file=sys.stderr)
    lines = None
    if len(argv) == 5 and argv[1] == "voiceprints":
        reason = voiceprints(argv[2], argv[3], argv[4])
    elif len(argv) == 5 and argv[1] == "match":
        reason = match(argv[2], argv[3], argv[4])
    elif len(argv) == 3 and argv[1] == "guess-lines":
        lines, reason = guess_lines(argv[2], warn)
    elif len(argv) == 6 and argv[1] == "learn":
        lines, reason = learn_files(argv[2], argv[3], argv[4], argv[5], warn)
        if reason:
            reason = "nothing learned: " + reason
    elif len(argv) == 3 and argv[1] == "list":
        lines, reason = list_library(argv[2], warn)
    elif len(argv) == 5 and argv[1] == "rename":
        lines, reason = update_library(argv[4], lambda data: rename(data, argv[2], argv[3]))
    elif len(argv) == 4 and argv[1] == "forget":
        lines, reason = update_library(argv[3], lambda data: forget(data, argv[2]))
    elif len(argv) == 3 and argv[1] == "trim":
        lines, reason = update_library(argv[2], trim)
    else:
        print("usage: voices.py voiceprints WHISPERX.json AUDIO OUT.json\n"
              "       voices.py match VOICEPRINTS.json LIBRARY.json OUT_GUESSES.json\n"
              "       voices.py guess-lines GUESSES.json\n"
              "       voices.py learn VOICEPRINTS.json GUESSES.json STATES.tsv LIBRARY.json\n"
              "       voices.py list LIBRARY\n"
              "       voices.py rename OLD NEW LIBRARY\n"
              "       voices.py forget REGEX LIBRARY\n"
              "       voices.py trim LIBRARY", file=sys.stderr)
        return 2
    if lines:
        print("\n".join(lines))
    if reason:
        print(reason, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
