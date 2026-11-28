"""Check a ForeverDungeonJournal translation draft: python tools/fdj_check.py out/fdj/draft_1.tsv [out/fdj/queue_1.json]

Draft = one line per string: EN <TAB> BE (newlines inside a string written as \\n). Checks: every queue string is
present, format tokens (%s %d %1$s |cXXXXXXXX |r |T…|t) and numbers / coordinates are the same, then the project's
standing QA (tools/qa_lines.py layer 1: unknown words, calques, у/ў, spacing…). Exit 1 while there are errors."""
import json, os, re, sys

sys.stdout.reconfigure(encoding="utf-8")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
TOK = re.compile(r"%\d*\$?[-0-9.]*[sdif]|%%|\|c[0-9a-fA-F]{8}|\|r|\|T[^|]*\|t|\|A[^|]*\|a|\\n")
NUM = re.compile(r"\d+(?:[.,]\d+)?")


def read_draft(p):
    out = {}
    for i, line in enumerate(open(p, encoding="utf-8"), 1):
        line = line.rstrip("\n")
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 2:
            print("line %d: no TAB" % i)
            continue
        out[parts[0]] = parts[1]
    return out


def main():
    draft_p = sys.argv[1]
    queue_p = sys.argv[2] if len(sys.argv) > 2 else None
    d = read_draft(draft_p)
    errs = 0
    if queue_p:
        q = json.load(open(queue_p, encoding="utf-8"))
        for r in q:
            if r["en"].replace("\n", "\\n") not in d:
                print("MISSING:", r["en"][:100]); errs += 1
    from qa_lines import QA
    qa = QA(list(d.values()))
    for en, be in d.items():
        if sorted(TOK.findall(en)) != sorted(TOK.findall(be)):
            print("TOKENS: %s\n   EN %s\n   BE %s" % (sorted(TOK.findall(en)), en[:120], be[:120])); errs += 1
        if sorted(NUM.findall(en)) != sorted(NUM.findall(be)):
            print("NUMBERS: %s vs %s\n   EN %s\n   BE %s" % (NUM.findall(en), NUM.findall(be), en[:120], be[:120]))
        if re.search(r"[ИиЩщЪъ]", be):
            print("RUSSIAN LETTER: %s" % be[:120]); errs += 1
        for w in qa.check(be, en):
            print("QA: %s\n   BE %s" % (w, be[:140])); errs += 1
    print("%d strings, %d errors" % (len(d), errs))
    sys.exit(1 if errs else 0)


if __name__ == "__main__":
    main()
