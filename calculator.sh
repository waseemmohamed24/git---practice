#!/usr/bin/env bash
set -euo pipefail

read -r -p "First number: " first
read -r -p "Operator (+, -, *, /): " operator
read -r -p "Second number: " second

case "$operator" in
    +|-|\*|/) ;;
    *)
        printf 'Error: unsupported operator "%s".\n' "$operator" >&2
        exit 2
        ;;
esac

awk -v a="$first" -v b="$second" -v op="$operator" '
BEGIN {
    number = "^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$"
    if (a !~ number || b !~ number) {
        print "Error: enter valid numbers." > "/dev/stderr"
        exit 2
    }

    a += 0
    b += 0

    if (op == "+") result = a + b
    else if (op == "-") result = a - b
    else if (op == "*") result = a * b
    else if (op == "/") {
        if (b == 0) {
            print "Error: division by zero." > "/dev/stderr"
            exit 2
        }
        result = a / b
    }

    printf "%.10g\n", result
}'
