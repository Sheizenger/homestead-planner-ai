#!/usr/bin/env python3
"""Static checks for the app layer, which cannot be built or tested on Linux.

Five things, all of which have reached the user's Xcode as a build failure
rather than being caught here:

1. Every catalog type id named in the app layer must actually exist.
2. Every engine type the app names must be spelled the way it is declared —
   a type nested inside another (`Sizing.VocabularyTerm`) does not resolve
   from a bare `VocabularyTerm`.
3. Every function the app calls must be declared somewhere. Three times a
   scripted edit slicing between two anchors has swallowed a helper that
   happened to sit between them, leaving the call behind.
4. Every file imports the module of every type it names.
5. Everything the app uses of the other two layers is public there. A struct
   without a written initialiser has one its own module can call and the app
   cannot, and the tests, which see internals, never notice.

On (1): the view layer keys tables by type id. A typo or a renamed catalog
entry makes the row silently unreachable: the object still shows, with the
fallback symbol, and nothing anywhere says the entry was never used. Three of these were already
dead by the time this check was written ("root-cellar" for "cellar",
"battery" for "battery-room", "electrical-panel" for nothing at all).

The app target can't be built or tested on Linux, so these are text checks
rather than tests — but they run everywhere, which a test of the app target
would not. `swiftc -parse` is no substitute: it checks syntax only, and every
one of these failures parsed cleanly.
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LIBRARY = ROOT / "swift/Sources/HomesteadEngine/ObjectLibrary.swift"
APP = ROOT / "Homestead/Homestead"

# Keys that are deliberately not catalog ids.
ALLOWED = {"light", "dark"}


def nested_engine_types() -> dict[str, str]:
    """Public types declared one level inside another public type."""
    nested: dict[str, str] = {}
    for path in sorted(ROOT.glob("swift/Sources/Homestead*/*.swift")):
        outer = None
        for line in path.read_text().splitlines():
            top = re.match(r"public (?:enum|struct|final class|class) (\w+)", line)
            if top:
                outer = top.group(1)
                continue
            inner = re.match(r"    public (?:enum|struct|final class|class) (\w+)", line)
            if inner and outer:
                nested[inner.group(1)] = outer
    return nested


def check_nested_types() -> list[str]:
    nested = nested_engine_types()
    if not nested:
        return []

    # Names the app declares itself shadow the engine's, legitimately — and a
    # Swift type is visible across its whole module, not just its own file.
    # Collecting these per file said `Massing` was unqualified in every file
    # but the one declaring it, which is nine false reports and a checker
    # nobody reads.
    declared = set()
    for path in APP.glob("*.swift"):
        declared |= set(re.findall(r"(?:enum|struct|final class|class) (\w+)", path.read_text()))

    failures = []
    for path in sorted(APP.glob("*.swift")):
        source = path.read_text()
        for name, owner in sorted(nested.items()):
            if name in declared:
                continue
            # Type positions only: after a colon, inside brackets, or as a
            # return type. Anything else is a value expression or prose.
            pattern = r"(?:: *|\[|-> *|<)(?<![.\w])" + re.escape(name) + r"(?![\w])"
            for line_number, line in enumerate(source.splitlines(), 1):
                stripped = line.strip()
                if stripped.startswith("//"):
                    continue
                if re.search(pattern, line):
                    failures.append(
                        f"{path.relative_to(ROOT)}:{line_number}: "
                        f'"{name}" is nested in {owner} — write "{owner}.{name}"'
                    )
    return failures


# Names that are Swift, SwiftUI, Foundation or a local closure rather than
# something this repo declares. Deliberately short: anything else that shows up
# is either a real miss or a name worth adding here on purpose.
BUILTIN_CALLS = {
    "abs", "min", "max", "sqrt", "pow", "hypot", "cos", "sin", "atan2", "floor", "ceil", "round",
    "print", "zip", "stride", "repeatElement", "swap", "type", "withAnimation",
    "assert", "precondition", "withTaskGroup", "fatalError", "dump", "unsafeBitCast",
    # `#selector(...)` and `#keyPath(...)` are language constructs that read
    # as calls to a regex.
    "selector", "keyPath",
}

# `return (`, `for (`, `if let (` and friends all look like calls to a regex.
SWIFT_KEYWORDS = {
    "return", "let", "var", "for", "if", "guard", "while", "switch", "case",
    "in", "where", "throw", "try", "await", "is", "as", "init", "self", "super",
    "escaping", "inout", "some", "any", "func", "else", "do", "catch", "defer",
    "repeat", "subscript", "willSet", "didSet", "get", "set", "throws", "rethrows",
    "private", "public", "internal", "fileprivate", "open", "static", "class",
}


def declared_functions() -> set[str]:
    names: set[str] = set()
    for pattern in ("swift/Sources/Homestead*/*.swift", "Homestead/Homestead/*.swift"):
        for path in ROOT.glob(pattern):
            source = path.read_text()
            names |= set(re.findall(r"\bfunc (\w+)", source))
            # Enum cases with payloads are constructors.
            names |= set(re.findall(r"\bcase (\w+)\(", source))
            # Local closures and bindings are callable too.
            names |= set(re.findall(r"\b(?:let|var) (\w+): *\([^)]*\) *->", source))
            # What the environment hands over to be called, like `dismiss`.
            names |= set(re.findall(r"@Environment\([^)]*\) private var (\w+)\b", source))
            # Closure parameters, too.
            names |= {n for group in re.findall(r"\{ ([\w, ]+) in\b", source) for n in re.split(r", *", group)}
    return names


def without_words(line: str) -> str:
    """The line without the text of its strings: "a register (XML)" calls
    nothing. A string with something worked out inside it is left whole."""
    return re.sub(r'"(?:[^"\\]|\\[^(])*"', '""', line)


def check_missing_calls() -> list[str]:
    """Calls to a lowercase name this repo neither declares nor inherits.

    Three times now a scripted edit that sliced between two anchors has
    swallowed a helper that happened to sit between them — `Palette`,
    `greenhouseInterior`, and a whole batch in `AxoKit` — leaving a call with
    no declaration. The file still parses; only Xcode notices, hours later.
    """
    known = declared_functions()
    failures = []
    for path in sorted(APP.glob("*.swift")):
        source = path.read_text()
        for line_number, line in enumerate(source.splitlines(), 1):
            stripped = line.strip()
            if stripped.startswith("//") or stripped.startswith("///"):
                continue
            for name in re.findall(r"(?<![\w.$])([a-z][A-Za-z0-9]*)\s*\(", without_words(line)):
                if name in known or name in BUILTIN_CALLS or name in SWIFT_KEYWORDS:
                    continue
                failures.append(f"{path.relative_to(ROOT)}:{line_number}: calls \"{name}\" but nothing declares it")
    return failures


# Which module each name comes from. Not every type — the ones that move
# between layers, which are the ones that get named in a file whose imports
# were written before they existed.
MODULE_OF = {
    "HomesteadCore": ["ProjectModel", "PlanDocument", "PlanTemplate", "ViewerPlan", "Variant", "ObjectPalette", "PlanStore", "PlanLibrary"],
    "HomesteadEngine": ["PlanObject", "Transform", "Polygon", "LShape", "WaterfrontModel",
                        "Waterfront", "ObjectLibrary", "Placement", "Sizing", "Plot", "PlanStatistics", "Warning"],
    "SwiftUI": ["Color", "Font", "View"],
}


def check_imports():
    """A type named without importing its module is a build failure, and
    `swiftc -parse` does not see it — it resolves nothing.

    Moving a type from one layer to another leaves its call sites parsing
    here and failing on the Mac.
    """
    failures = []
    for path in sorted(APP.glob("*.swift")):
        source = path.read_text()
        imported = set(re.findall(r"^import (\w+)", source, re.M))
        body = "\n".join(
            line for line in source.splitlines() if not line.strip().startswith("//")
        )
        for module, names in MODULE_OF.items():
            if module in imported:
                continue
            for name in names:
                if re.search(r"(?<![\w.])" + name + r"\b", body):
                    failures.append(
                        f"{path.relative_to(ROOT)}: names `{name}` but does not import {module}"
                    )
                    break
        # What is inside these belongs to the engine as well, named or not.
        inside = re.search(r"\.(plot|brief|transform|metadata|warnings|analytics)\??\.[a-z]\w*", body)
        if inside and "HomesteadEngine" not in imported:
            failures.append(f"{path.relative_to(ROOT)}: reads `{inside.group(0)}` but does not import HomesteadEngine")
    return failures


def check_access() -> list[str]:
    """What the app calls in the other layers and is not let to."""
    public, hidden, closed = set(), {}, set()
    for path in sorted(ROOT.glob("swift/Sources/Homestead*/*.swift")):
        source = path.read_text()
        for line in source.splitlines():
            found = re.match(r"\s*((?:@\w+ |public |private\(set\) |private |fileprivate |internal |static |final |nonisolated |mutating |indirect )*)(func|var|let|case) (\w+)", line)
            if not found:
                continue
            modifiers, kind, name = found.groups()
            if "public" in modifiers or kind == "case":
                public.add(name)
                # `public static let smallest = 1.0, largest = 2.0`
                if kind in ("let", "var"):
                    public |= set(re.findall(r", (\w+)(?:: [\w.]+)? = ", line))
            elif len(line) - len(line.lstrip()) <= 8:
                hidden.setdefault(name, path.name)
        # Structs whose only initialiser is the one the compiler writes.
        for indent, name in re.findall(r"^( *)public struct (\w+)", source, re.M):
            body = re.search(r"^" + indent + r"public struct " + name + r"\b.*?^" + indent + r"\}", source, re.M | re.S)
            if body and not re.search(r"^" + indent + r"    public init", body.group(0), re.M):
                closed.add((bool(indent), name))
        for name in re.findall(r"extension (?:\w+\.)*(\w+)[^{]*\{\s*(?:///[^\n]*\n\s*)*public init", source):
            closed -= {(True, name), (False, name)}

    app = {path: path.read_text() for path in sorted(APP.glob("*.swift"))}
    own = {name for source in app.values() for name in re.findall(r"(?:struct|class|enum|func|var|let|case) (\w+)", source)}
    types = {name for path in ROOT.glob("swift/Sources/Homestead*/*.swift")
             for name in re.findall(r"public (?:enum|struct|final class|class) (\w+)", path.read_text())}
    failures = []
    for path, source in app.items():
        for number, line in enumerate(source.splitlines(), 1):
            if line.strip().startswith("//"):
                continue
            # A nested one is always written with its owner; bare, the name is
            # somebody else's, as SwiftUI's `Path` is.
            for dot, name in re.findall(r"(\.?)\b([A-Z]\w*)\(", line):
                if (bool(dot), name) in closed and name not in own:
                    failures.append(f"{path.relative_to(ROOT)}:{number}: makes {name}, which has no public initialiser")
            for owner, name in re.findall(r"\b([A-Z]\w*)\.([a-z]\w*)\b", line):
                if owner in types and owner not in own and name in hidden and name not in public:
                    failures.append(f"{path.relative_to(ROOT)}:{number}: uses {owner}.{name}, which is not public in {hidden[name]}")
            for name in re.findall(r"\bmodel\.([a-z]\w*)\b", line):
                if name in hidden and name not in public and name not in own:
                    failures.append(f"{path.relative_to(ROOT)}:{number}: uses model.{name}, which is not public in {hidden[name]}")
    return failures


def main() -> int:
    known = set(re.findall(r'id: "([a-z0-9\-]+)"', LIBRARY.read_text()))
    if not known:
        print(f"error: no type ids found in {LIBRARY}", file=sys.stderr)
        return 1

    failures, tables = [], 0
    for path in sorted(APP.glob("*.swift")):
        source = path.read_text()
        used = set()
        # Only tables of symbols: a dictionary of anything else has its own keys.
        for table in re.findall(r"let byType[^\[]*\[[^\]]*\] = \[(.*?)\n    \]", source, re.S):
            used |= set(re.findall(r'"([a-z0-9][a-z0-9\-]*)":', table))
        tables += bool(used)
        for name in sorted(used - known - ALLOWED):
            failures.append(f"{path.relative_to(ROOT)}: \"{name}\" is not a catalog type id")

    if not tables:
        failures.append("no table keyed by type id was found, so none was checked")
    failures += check_nested_types()
    failures += check_missing_calls()
    failures += check_imports()
    failures += check_access()

    for failure in failures:
        print(f"error: {failure}", file=sys.stderr)
    if failures:
        print(f"\n{len(failures)} problem{'' if len(failures) == 1 else 's'} in the app layer.", file=sys.stderr)
        return 1
    print(f"app layer ok ({len(known)} catalog type ids, {len(nested_engine_types())} nested engine types)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
