"""Reads literal Lua data (mapinfo.lua, metal layout files) from text. Nothing is ever executed.

Only table constructors, strings, numbers, booleans, nil, references to constants assigned earlier and
arithmetic on numbers (+ - * / and brackets, e.g. `5120 - 240`) are understood. Any other expression becomes
UNKNOWN. All numbers are floating point (as in the engine), so no value and no calculation grows without bound.
"""
import re

MAX_TEXT = 1024 * 1024
MAX_DEPTH = 40
MAX_HEX = 18  # characters of a hexadecimal number (64 bit)


class NotLiteral(ValueError):
    """The text needs execution to be understood."""


class _Unknown:
    def __repr__(self):
        return "UNKNOWN"


UNKNOWN = _Unknown()

_TOKEN = re.compile(r"""
    (?P<space>\s+)
  | (?P<long>(?P<dashes>--)?\[(?P<eq>=*)\[)
  | (?P<comment>--[^\n]*)
  | (?P<str>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')
  | (?P<num>0[xX][0-9a-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)
  | (?P<name>[A-Za-z_]\w*)
  | (?P<op>\.\.\.|\.\.|==|~=|<=|>=|[-+*/%^\#<>=(){}\[\];:,.])
""", re.S | re.X)
_ESCAPES = {"n": "\n", "t": "\t", "r": "\r"}
_OPENERS = {"(", "{", "[", "function", "if", "do", "repeat"}
_CLOSERS = {")", "}", "]", "end", "until"}


def tokenize(text):
    if len(text) > MAX_TEXT:
        raise ValueError("Lua file too large")
    out, pos = [], 0
    while pos < len(text):
        m = _TOKEN.match(text, pos)
        if not m:
            raise NotLiteral("unreadable Lua at offset %d" % pos)
        pos = m.end()
        kind = m.lastgroup
        if kind in ("space", "comment"):
            continue
        if kind == "long":
            # Searched by hand: a pattern would scan to the end of the text once per unclosed opener.
            closer = "]" + m.group("eq") + "]"
            end = text.find(closer, pos)
            if end < 0:  # a syntax error in Lua as well
                raise NotLiteral("long bracket not closed at offset %d" % m.start())
            if not m.group("dashes"):
                out.append(("str", text[pos:end]))
            pos = end + len(closer)
        elif kind == "str":
            out.append(("str", re.sub(r"\\(.)", lambda e: _ESCAPES.get(e.group(1), e.group(1)),
                                      m.group()[1:-1], flags=re.S)))
        elif kind == "num":
            raw = m.group()
            if raw[:2] in ("0x", "0X"):
                if len(raw) > MAX_HEX:
                    raise NotLiteral("hexadecimal number too long")
                out.append(("num", float(int(raw, 16))))
            else:
                out.append(("num", float(raw)))
        else:
            out.append((kind, m.group()))
    return out


def _is_number(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


class _Parser:
    def __init__(self, tokens, constants=None):
        self.t, self.i, self.constants = tokens, 0, constants if constants is not None else {}

    def peek(self, ahead=0):
        j = self.i + ahead
        return self.t[j] if j < len(self.t) else ("eof", "")

    def take(self):
        tok = self.peek()
        self.i += 1
        return tok

    def _ends_value(self):
        kind, v = self.peek()
        if kind == "eof" or (kind == "op" and v in (",", ";", "}")):
            return True
        # A following statement ends a top-level value.
        return kind == "name" and v not in ("and", "or")

    def value(self, depth=0):
        if depth > MAX_DEPTH:
            raise NotLiteral("tables nested too deeply")
        start = self.i
        kind, v = self.take()
        result = UNKNOWN
        if kind == "op" and v == "{":
            result = self.table(depth + 1)
        elif kind == "str":
            result = v
        elif kind == "num" or v in ("-", "(") or (kind == "name" and _is_number(self.constants.get(v))):
            self.i = start
            result = self.arithmetic(depth)
        elif kind == "name" and v in ("true", "false", "nil"):
            result = {"true": True, "false": False, "nil": None}[v]
        elif kind == "name" and v in self.constants:
            result = self.constants[v]
        if result is not UNKNOWN and self._ends_value():
            return result
        self.i = start
        self.skip()
        return UNKNOWN

    def arithmetic(self, depth, level=0):
        """Folds a sum (level 0) or product (level 1) of numbers; UNKNOWN for anything else."""
        if level == 2:
            return self.operand(depth)
        result = self.arithmetic(depth, level + 1)
        while result is not UNKNOWN and self.peek()[0] == "op" and self.peek()[1] in (("+", "-"), ("*", "/"))[level]:
            op = self.take()[1]
            other = self.arithmetic(depth, level + 1)
            if other is UNKNOWN or (op == "/" and other == 0):
                return UNKNOWN
            result = {"+": lambda a, b: a + b, "-": lambda a, b: a - b, "*": lambda a, b: a * b,
                      "/": lambda a, b: a / b}[op](result, other)
        return result

    def operand(self, depth):
        if depth > MAX_DEPTH:
            raise NotLiteral("expression nested too deeply")
        kind, v = self.take()
        if kind == "num":
            return v
        if kind == "name" and _is_number(self.constants.get(v)):
            return self.constants[v]
        if v == "-" and kind == "op":
            inner = self.operand(depth + 1)
            return UNKNOWN if inner is UNKNOWN else -inner
        if v == "(" and kind == "op":
            inner = self.arithmetic(depth + 1)
            return inner if self.take() == ("op", ")") else UNKNOWN
        return UNKNOWN

    def skip(self):
        """Skips one expression up to the next separator on this level."""
        level = 0
        while self.i < len(self.t):
            kind, v = self.peek()
            if kind != "str":
                if level == 0 and (v in (",", ";") or v in _CLOSERS):
                    return
                if v in _OPENERS:
                    level += 1
                elif v in _CLOSERS:
                    level -= 1
            self.i += 1

    def table(self, depth):
        out, index = {}, 1
        while True:
            kind, v = self.peek()
            if kind == "eof":
                raise NotLiteral("table not closed")
            if kind == "op" and v == "}":
                self.take()
                return out
            if kind == "op" and v in (",", ";"):
                self.take()
                continue
            if kind == "name" and self.peek(1) == ("op", "="):
                self.i += 2
                out[v] = self.value(depth)
            elif kind == "op" and v == "[":
                self.take()
                key = self.value_in_brackets()
                if self.take() != ("op", "]") or self.take() != ("op", "="):
                    raise NotLiteral("unreadable table key")
                item = self.value(depth)
                if key is not UNKNOWN:
                    out[key] = item
            else:
                before = self.i
                out[index] = self.value(depth)
                index += 1
                if self.i == before:
                    raise NotLiteral("unreadable table entry")

    def value_in_brackets(self):
        kind, v = self.peek()
        if kind in ("str", "num") and self.peek(1) == ("op", "]"):
            self.take()
            return v
        self.skip()
        return UNKNOWN


def find_table(text, name):
    """The table assigned to `name` (first occurrence of `name = {`), else the first `return {`; None if absent."""
    tokens = tokenize(text)
    for wanted in ([("name", name), ("op", "="), ("op", "{")], [("name", "return"), ("op", "{")]):
        for i in range(len(tokens) - len(wanted) + 1):
            if tokens[i:i + len(wanted)] == wanted:
                p = _Parser(tokens)
                p.i = i + len(wanted)
                return p.table(1)
    return None


def evaluate(text):
    """Value of a data-only chunk: assignments of literals followed by `return <literal>`. Raises NotLiteral."""
    p = _Parser(tokenize(text))
    while True:
        kind, v = p.take()
        if kind == "op" and v == ";":
            continue
        if kind == "name" and v == "return":
            result = p.value()
            while p.peek() == ("op", ";"):
                p.take()
            if result is UNKNOWN or p.peek()[0] != "eof":
                raise NotLiteral("return value is computed")
            return result
        if kind == "name" and v == "local":
            kind, v = p.take()
        if kind != "name" or v in ("function", "if", "for", "while") or p.take() != ("op", "="):
            raise NotLiteral("file contains code")
        item = p.value()
        if item is UNKNOWN:
            raise NotLiteral("value of %s is computed" % v)
        p.constants[v] = item


def lower_keys(value, done=None, depth=0):
    """Engine behaviour for map settings: keys are case insensitive.

    A table used in several places (a constant) is converted once and stays shared: copying it per use would
    double the work with every level of `local b = { a, a }`.
    """
    if not isinstance(value, dict):
        return value
    done = {} if done is None else done
    if id(value) not in done:
        if depth > MAX_DEPTH:
            raise NotLiteral("tables nested too deeply")
        done[id(value)] = {k.lower() if isinstance(k, str) else k: lower_keys(v, done, depth + 1)
                           for k, v in value.items()}
    return done[id(value)]
