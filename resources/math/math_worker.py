#!/usr/bin/env python3
"""Isolated SymPy worker for RebeccAI.

Reads one typed JSON request from stdin, writes one typed JSON response to stdout.
The request contains our own AST, never user source or Python code. This file is
defense in depth: it validates the AST again and maps only whitelisted nodes.
"""
import json
import re
import resource
import signal
import sys
import time

import sympy as sp

MAX_EXPRESSION = 4096
MAX_DEPTH = 32
MAX_NODES = 512
MAX_INTEGER_DIGITS = 200
MAX_EXPONENT = 1000
MAX_FACTORIAL = 1000
MAX_MATRIX = 10
MAX_VARIABLES = 8
MAX_EQUATIONS = 8
MAX_PRECISION = 100
MAX_OUTPUT = 65536
WORKER_SECONDS = 10

NUMBER_RE = re.compile(r"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$")
IDENTIFIER_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_]{0,31}$")

FUNCTIONS = {
    "abs": sp.Abs,
    "sqrt": sp.sqrt,
    "exp": sp.exp,
    "sin": sp.sin,
    "cos": sp.cos,
    "tan": sp.tan,
    "asin": sp.asin,
    "acos": sp.acos,
    "atan": sp.atan,
    "sinh": sp.sinh,
    "cosh": sp.cosh,
    "tanh": sp.tanh,
    "factorial": sp.factorial,
}

CONSTANTS = {"pi": sp.pi, "e": sp.E, "oo": sp.oo}


class MathFailure(Exception):
    def __init__(self, code, message=""):
        super().__init__(message or code)
        self.code = code
        self.message = message or code


def fail(code, message=""):
    raise MathFailure(code, message)


def on_alarm(_signum, _frame):
    raise TimeoutError("math worker timeout")


def set_limits():
    try:
        resource.setrlimit(resource.RLIMIT_CPU, (WORKER_SECONDS, WORKER_SECONDS))
        resource.setrlimit(resource.RLIMIT_FSIZE, (1024 * 1024, 1024 * 1024))
        resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    except (OSError, ValueError):
        pass
    signal.signal(signal.SIGALRM, on_alarm)
    signal.alarm(WORKER_SECONDS)
    if hasattr(sys, "set_int_max_str_digits"):
        try:
            sys.set_int_max_str_digits(100_000)
        except ValueError:
            pass


def validate_number(value):
    if not isinstance(value, str) or len(value) > 220 or not NUMBER_RE.match(value):
        fail("syntax", "invalid number literal")
    digits = sum(character.isdigit() for character in value.split("e")[0].split("E")[0])
    if digits > MAX_INTEGER_DIGITS:
        fail("integer-digits", "too many digits")
    exponent = 0
    if "e" in value.lower():
        try:
            exponent = int(value.lower().split("e", 1)[1])
        except ValueError:
            fail("syntax", "invalid exponent")
    if abs(exponent) > MAX_EXPONENT:
        fail("number-too-large", "literal exponent is too large")


def validate_ast(node, variables, depth=0, counter=None):
    if counter is None:
        counter = [0]
    if not isinstance(node, dict):
        fail("syntax", "AST node must be an object")
    counter[0] += 1
    if counter[0] > MAX_NODES:
        fail("ast-nodes", "too many AST nodes")
    if depth > MAX_DEPTH:
        fail("ast-depth", "AST is too deep")
    kind = node.get("kind")
    if kind == "number":
        validate_number(node.get("value"))
        return
    if kind == "symbol":
        name = node.get("name")
        if not isinstance(name, str) or name not in variables:
            fail("unknown-symbol", "undeclared symbol")
        return
    if kind == "constant":
        if node.get("name") not in CONSTANTS:
            fail("unknown-function", "unknown constant")
        return
    if kind == "negate":
        validate_ast(node.get("arg"), variables, depth + 1, counter)
        return
    if kind in ("add", "multiply"):
        args = node.get("args")
        if not isinstance(args, list) or not args:
            fail("syntax", "empty operator")
        for arg in args:
            validate_ast(arg, variables, depth + 1, counter)
        return
    if kind in ("subtract", "divide", "power"):
        validate_ast(node.get("left") if kind != "power" else node.get("base"),
                     variables, depth + 1, counter)
        validate_ast(node.get("right") if kind != "power" else node.get("exponent"),
                     variables, depth + 1, counter)
        return
    if kind == "function":
        name = node.get("name")
        args = node.get("args")
        if name not in FUNCTIONS and name not in ("log", "ln"):
            fail("unknown-function", "function is not whitelisted")
        if not isinstance(args, list) or not args:
            fail("syntax", "empty function call")
        if name in ("log", "ln") and len(args) not in (1, 2):
            fail("unknown-function", "log arity")
        if name not in ("log", "ln") and len(args) != 1:
            fail("unknown-function", "function arity")
        for arg in args:
            validate_ast(arg, variables, depth + 1, counter)
        return
    if kind == "matrix":
        rows = node.get("rows")
        if not isinstance(rows, list) or not rows or not isinstance(rows[0], list) or not rows[0]:
            fail("matrix-shape", "empty matrix")
        width = len(rows[0])
        if len(rows) > MAX_MATRIX or width > MAX_MATRIX:
            fail("matrix-shape", "matrix is too large")
        for row in rows:
            if not isinstance(row, list) or len(row) != width:
                fail("matrix-rectangular", "ragged matrix")
            for value in row:
                validate_ast(value, variables, depth + 1, counter)
        return
    fail("syntax", "unknown AST node")


def number(value):
    try:
        return sp.Rational(value)
    except (TypeError, ValueError, ZeroDivisionError):
        fail("syntax", "invalid number")


def expression(node, symbols):
    kind = node["kind"]
    if kind == "number":
        return number(node["value"])
    if kind == "symbol":
        return symbols[node["name"]]
    if kind == "constant":
        return CONSTANTS[node["name"]]
    if kind == "negate":
        return -expression(node["arg"], symbols)
    if kind == "add":
        return sp.Add(*[expression(arg, symbols) for arg in node["args"]])
    if kind == "multiply":
        return sp.Mul(*[expression(arg, symbols) for arg in node["args"]])
    if kind == "subtract":
        return sp.Add(expression(node["left"], symbols), -expression(node["right"], symbols))
    if kind == "divide":
        return expression(node["left"], symbols) / expression(node["right"], symbols)
    if kind == "power":
        return sp.Pow(expression(node["base"], symbols), expression(node["exponent"], symbols))
    if kind == "function":
        name = node["name"]
        args = [expression(arg, symbols) for arg in node["args"]]
        if name in ("log", "ln"):
            return sp.log(args[0]) if len(args) == 1 else sp.log(args[0], args[1])
        return FUNCTIONS[name](*args)
    if kind == "matrix":
        return sp.Matrix([[expression(value, symbols) for value in row] for row in node["rows"]])
    fail("syntax", "unknown AST node")


def make_symbols(variables, assumptions, domain):
    result = {}
    for name in variables:
        kwargs = {}
        for item in assumptions:
            if item.get("symbol") != name:
                continue
            kind = item.get("kind")
            if kind == "greaterThanZero":
                kwargs["positive"] = True
            elif kind == "greaterOrEqualZero":
                kwargs["nonnegative"] = True
            elif kind == "lessThanZero":
                kwargs["negative"] = True
            elif kind == "lessOrEqualZero":
                kwargs["nonpositive"] = True
            elif kind == "notZero":
                kwargs["nonzero"] = True
            elif kind == "real":
                kwargs["real"] = True
            elif kind == "positive":
                kwargs["positive"] = True
            elif kind == "negative":
                kwargs["negative"] = True
            elif kind == "integer":
                kwargs["integer"] = True
            else:
                fail("invalid-assumption", "unknown assumption kind")
        if domain == "real" and not any(key in kwargs for key in
                                        ("positive", "negative", "nonnegative", "nonpositive", "integer")):
            kwargs.setdefault("real", True)
        try:
            result[name] = sp.Symbol(name, **kwargs)
        except Exception as error:  # SymPy raises for inconsistent assumptions.
            fail("invalid-assumption", str(error))
    return result


def is_finite_set(value):
    return isinstance(value, sp.FiniteSet)


def set_status(value):
    if value == sp.EmptySet or (hasattr(value, "is_empty") and value.is_empty is True):
        return "no-solution"
    if is_finite_set(value):
        return "exact"
    if value in (sp.S.Reals, sp.S.Complexes, sp.S.UniversalSet):
        return "infinite-family"
    if isinstance(value, sp.ConditionSet):
        return "unevaluated"
    if isinstance(value, (sp.ImageSet, sp.Union, sp.Intersection, sp.Complement, sp.Interval)):
        return "infinite-family"
    return "unevaluated"


def solution_dict(values, variables):
    return {name: sp.sstr(value) for name, value in zip(variables, values)}


def denominator_conditions(original, variables, symbols):
    result = []
    try:
        denominator = sp.denom(sp.together(original))
    except Exception:
        return result
    if denominator.is_number:
        return result
    for variable in variables:
        try:
            roots = sp.solve(denominator, symbols[variable])
        except Exception:
            roots = []
        for root in roots:
            if getattr(root, "free_symbols", set()):
                result.append(f"{variable} != {sp.sstr(root)}")
            else:
                result.append(f"{variable} != {sp.sstr(root)}")
    if not result:
        result.append(f"{sp.sstr(denominator)} != 0")
    return result


def compute(request):
    operation = request.get("operation")
    variables = request.get("variables", [])
    assumptions = request.get("assumptions", [])
    domain = request.get("domain", "real")
    precision = int(request.get("precision") or 30)
    if operation not in {
        "evaluate", "simplify", "factor", "expand", "solve", "derivative", "integral",
        "limit", "determinant", "rank", "inverse", "multiply", "transpose",
    }:
        fail("invalid-operation-field", "unknown operation")
    if not isinstance(variables, list) or len(variables) > MAX_VARIABLES:
        fail("too-many-variables", "too many variables")
    if len(set(variables)) != len(variables) or not all(
            isinstance(name, str) and IDENTIFIER_RE.match(name) for name in variables):
        fail("invalid-operation-field", "invalid variables")
    if not (1 <= precision <= MAX_PRECISION):
        fail("invalid-precision", "precision is out of range")
    if not isinstance(assumptions, list):
        fail("invalid-assumption", "assumptions must be a list")
    for item in assumptions:
        if not isinstance(item, dict) or item.get("symbol") not in variables:
            fail("invalid-assumption", "assumption symbol is not declared")

    symbols = make_symbols(variables, assumptions, domain)
    expression_ast = request.get("expression")
    if expression_ast is not None:
        validate_ast(expression_ast, set(variables))
    equations = request.get("equations") or []
    if len(equations) > MAX_EQUATIONS:
        fail("too-many-equations", "too many equations")
    for equation in equations:
        if not isinstance(equation, dict):
            fail("syntax", "invalid equation")
        validate_ast(equation.get("lhs"), set(variables))
        validate_ast(equation.get("rhs"), set(variables))
    matrix_b = request.get("matrixB")
    if matrix_b is not None:
        validate_ast(matrix_b, set(variables))
    lower = request.get("lower")
    upper = request.get("upper")
    if lower is not None:
        validate_ast(lower, set(variables))
    if upper is not None:
        validate_ast(upper, set(variables))

    warnings = []
    conditions = []
    solutions = None
    matrix = None
    family = None
    normalized = None
    exact = None
    approximate = None
    result = None

    if operation == "solve":
        if not equations:
            fail("syntax", "no equations")
        eqs = [sp.Eq(expression(item["lhs"], symbols), expression(item["rhs"], symbols), evaluate=False)
               for item in equations]
        normalized = "; ".join(sp.sstr(equation) for equation in eqs)
        if len(eqs) == 1 and len(variables) == 1:
            variable = symbols[variables[0]]
            try:
                solved = sp.solveset(eqs[0], variable,
                                     domain=sp.S.Reals if domain == "real" else sp.S.Complexes)
            except (NotImplementedError, ValueError):
                fail("unevaluated", "solveset could not evaluate the equation")
            status = set_status(solved)
            if status == "exact":
                values = sorted(solved.args, key=sp.default_sort_key)
                solutions = [{variables[0]: sp.sstr(value)} for value in values]
                exact = sp.sstr(solved)
                result = solved
            elif status == "infinite-family":
                family = sp.sstr(solved)
                exact = family
                result = solved
            elif status == "no-solution":
                exact = sp.sstr(solved)
                result = solved
            else:
                warnings.append("the equation has not been resolved to a finite set")
                exact = sp.sstr(solved)
                result = solved
        else:
            try:
                solved = sp.solve(eqs, [symbols[name] for name in variables], dict=True)
            except (NotImplementedError, ValueError):
                fail("unevaluated", "solve could not evaluate the system")
            if not solved:
                status = "no-solution"
                exact = "no solutions"
                result = sp.EmptySet
            else:
                rows = []
                infinite = False
                for item in solved:
                    values = [item.get(symbols[name]) for name in variables]
                    if any(value is None for value in values) or any(
                            getattr(value, "free_symbols", set()) for value in values):
                        infinite = True
                        break
                    rows.append({name: sp.sstr(value) for name, value in zip(variables, values)})
                if infinite:
                    status = "infinite-family"
                    families = []
                    for item in solved:
                        families.append("; ".join(
                            f"{name} = {sp.sstr(item[symbols[name]])}" if symbols[name] in item else name
                            for name in variables))
                    family = " | ".join(families)
                    exact = family
                    result = solved
                else:
                    status = "exact"
                    solutions = rows
                    exact = "; ".join(
                        ", ".join(f"{name} = {row[name]}" for name in variables) for row in rows)
                    result = solved
        if result is not None and exact is None:
            exact = sp.sstr(result)

    elif operation in ("evaluate", "simplify", "factor", "expand"):
        if expression_ast is None:
            fail("syntax", "missing expression")
        original = expression(expression_ast, symbols)
        if original in (sp.zoo, sp.nan):
            fail("division-by-zero", "division by zero")
        normalized = sp.sstr(original)
        conditions = denominator_conditions(original, variables, symbols)
        if operation == "factor":
            result = sp.factor(original)
        elif operation == "expand":
            result = sp.expand(original)
        else:
            result = sp.simplify(original)
        exact = sp.sstr(result)
        status = "exact"
        if result.has(sp.Integral, sp.Limit, sp.Derivative):
            status = "unevaluated"
            warnings.append("the expression was not fully evaluated")

    elif operation == "derivative":
        if expression_ast is None or len(variables) != 1:
            fail("syntax", "derivative needs one variable")
        order = int(request.get("order") or 1)
        if order < 1 or order > 5:
            fail("invalid-order", "derivative order")
        original = expression(expression_ast, symbols)
        normalized = sp.sstr(original)
        result = sp.diff(original, symbols[variables[0]], order)
        exact = sp.sstr(result)
        status = "exact" if not result.has(sp.Derivative) else "unevaluated"

    elif operation == "integral":
        if expression_ast is None or len(variables) != 1:
            fail("syntax", "integral needs one variable")
        original = expression(expression_ast, symbols)
        normalized = sp.sstr(original)
        variable = symbols[variables[0]]
        if lower is not None or upper is not None:
            if lower is None or upper is None:
                fail("invalid-operation-field", "both integral bounds are required")
            low = expression(lower, symbols)
            high = expression(upper, symbols)
            result = sp.integrate(original, (variable, low, high))
        else:
            result = sp.integrate(original, variable)
            warnings.append("indefinite integral omits the constant of integration")
        if result in (sp.nan, sp.zoo):
            fail("engine-error", "the integral is divergent or undefined")
        exact = sp.sstr(result)
        status = "exact" if not result.has(sp.Integral) else "unevaluated"

    elif operation == "limit":
        if expression_ast is None or len(variables) != 1 or upper is None:
            fail("invalid-operation-field", "limit needs a variable and a point")
        original = expression(expression_ast, symbols)
        normalized = sp.sstr(original)
        variable = symbols[variables[0]]
        point = expression(upper, symbols)
        direction = request.get("direction") or "both"
        if direction not in ("both", "left", "right"):
            fail("invalid-operation-field", "limit direction")
        result = sp.limit(original, variable, point,
                          dir="+-" if direction == "both" else ("+" if direction == "right" else "-"))
        if result.has(sp.Limit):
            status = "unevaluated"
            warnings.append("the limit was not resolved")
        elif isinstance(result, sp.AccumBounds):
            status = "conditions"
            conditions.append(f"limit is bounded: {sp.sstr(result)}")
        else:
            status = "exact"
        exact = sp.sstr(result)

    elif operation in ("determinant", "rank", "inverse", "multiply", "transpose"):
        if expression_ast is None:
            fail("syntax", "missing matrix")
        first = expression(expression_ast, symbols)
        if not isinstance(first, sp.MatrixBase):
            fail("matrix-shape", "expected a matrix")
        normalized = sp.sstr(first)
        if operation == "transpose":
            result = first.T
        elif operation == "determinant":
            result = first.det()
        elif operation == "rank":
            result = sp.Integer(first.rank())
        elif operation == "inverse":
            try:
                result = first.inv()
            except Exception:
                fail("singular-matrix", "matrix is singular")
        else:
            if matrix_b is None:
                fail("invalid-operation-field", "matrixB is required")
            second = expression(matrix_b, symbols)
            if not isinstance(second, sp.MatrixBase) or first.cols != second.rows:
                fail("matrix-shape", "matrix dimensions do not match")
            result = first * second
        exact = sp.sstr(result)
        status = "exact"
        if isinstance(result, sp.MatrixBase):
            matrix = [[sp.sstr(value) for value in row] for row in result.tolist()]

    else:
        fail("invalid-operation-field", "unsupported operation")

    if operation != "solve":
        if status == "exact" and not isinstance(result, sp.MatrixBase):
            if getattr(result, "free_symbols", set()):
                pass
            elif result.is_number and not result.is_Integer and not result.is_Rational:
                try:
                    approximate = sp.sstr(sp.N(result, precision))
                except Exception:
                    approximate = None
            elif result in (sp.oo, -sp.oo):
                approximate = sp.sstr(result)
        if result is not None:
            try:
                latex = sp.latex(result)
            except Exception:
                latex = None
        else:
            latex = None
    else:
        try:
            latex = sp.latex(result) if result is not None else None
        except Exception:
            latex = None

    if exact is None:
        fail("unevaluated", "no result")

    return {
        "status": status if status != "no-solution" else "no-solution",
        "normalized": normalized,
        "exact": exact,
        "approx": approximate,
        "latex": latex,
        "matrix": matrix,
        "solutions": solutions,
        "family": family,
        "conditions": conditions,
        "warnings": warnings,
    }


def main():
    set_limits()
    started = None
    request = None
    try:
        request = json.load(sys.stdin)
        if not isinstance(request, dict):
            fail("syntax", "request must be an object")
        request_id = request.get("requestID")
        if not isinstance(request_id, str) or not request_id:
            fail("syntax", "missing requestID")
        started = time.monotonic()
        result = compute(request)
        response = {
            "requestID": request_id,
            "operation": request.get("operation"),
            **result,
            "engine": {"name": "sympy", "version": sp.__version__},
            "elapsedMs": int((time.monotonic() - started) * 1000),
        }
    except MathFailure as error:
        response = {
            "requestID": request.get("requestID") if isinstance(request, dict) else "",
            "operation": request.get("operation") if isinstance(request, dict) else None,
            "status": "error",
            "errorCode": error.code,
            "errorMessage": error.message[:1000],
            "engine": {"name": "sympy", "version": sp.__version__},
        }
    except TimeoutError:
        response = {
            "requestID": request.get("requestID") if isinstance(request, dict) else "",
            "operation": request.get("operation") if isinstance(request, dict) else None,
            "status": "timeout",
            "errorCode": "timeout",
            "errorMessage": "math worker timed out",
            "engine": {"name": "sympy", "version": sp.__version__},
        }
    except MemoryError:
        response = {
            "requestID": request.get("requestID") if isinstance(request, dict) else "",
            "operation": request.get("operation") if isinstance(request, dict) else None,
            "status": "error",
            "errorCode": "resource-limit",
            "errorMessage": "out of memory",
            "engine": {"name": "sympy", "version": sp.__version__},
        }
    except ZeroDivisionError:
        response = {
            "requestID": request.get("requestID") if isinstance(request, dict) else "",
            "operation": request.get("operation") if isinstance(request, dict) else None,
            "status": "error",
            "errorCode": "division-by-zero",
            "errorMessage": "division by zero",
            "engine": {"name": "sympy", "version": sp.__version__},
        }
    except Exception as error:  # Keep the protocol line even for an engine bug.
        response = {
            "requestID": request.get("requestID") if isinstance(request, dict) else "",
            "operation": request.get("operation") if isinstance(request, dict) else None,
            "status": "error",
            "errorCode": "engine-error",
            "errorMessage": f"{type(error).__name__}: {error}"[:1000],
            "engine": {"name": "sympy", "version": sp.__version__},
        }
    finally:
        signal.alarm(0)
    encoded = json.dumps(response, ensure_ascii=False, separators=(",", ":"))
    if len(encoded.encode("utf-8")) > MAX_OUTPUT:
        encoded = json.dumps({
            "requestID": response.get("requestID", ""),
            "operation": response.get("operation"),
            "status": "error",
            "errorCode": "output-too-large",
            "errorMessage": "response exceeds 64 KiB",
            "engine": {"name": "sympy", "version": sp.__version__},
        }, ensure_ascii=False, separators=(",", ":"))
    sys.stdout.write(encoded + "\n")


if __name__ == "__main__":
    main()
