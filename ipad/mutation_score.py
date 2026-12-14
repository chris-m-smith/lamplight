"""Prints the mutation score and every surviving mutant, and fails below MUTATION_THRESHOLD."""
import json
import os
import sys

KILLED = {"failed", "buildError", "runtimeError", "timeOut"}


def main(path):
    if not os.path.exists(path):
        raise SystemExit("no report")
    report = json.load(open(path))
    if os.environ.get("MUTATION_DEBUG"):
        print(json.dumps(report)[:3000])
    killed = total = 0
    survivors = []
    for entry in report.get("fileReports", []):
        for mutant in entry.get("appliedOperators", []):
            total += 1
            if mutant.get("testSuiteOutcome") in KILLED:
                killed += 1
            else:
                point = mutant.get("mutationPoint", {})
                position = point.get("position", {})
                survivors.append("%s %s:%s %s | %s" % (
                    mutant.get("testSuiteOutcome"), entry.get("fileName"), position.get("line"),
                    point.get("mutationOperatorId"), (mutant.get("mutationSnapshot") or {}).get("description", "")))
    score = 100.0 * killed / max(1, total)
    print("SCORE %d/%d = %.1f%%" % (killed, total, score))
    for line in survivors:
        print(line)
    threshold = float(os.environ.get("MUTATION_THRESHOLD", "0"))
    if total == 0 or score < threshold:
        raise SystemExit("The mutation score is below %.0f%%." % threshold)


if __name__ == "__main__":
    main(sys.argv[1])
