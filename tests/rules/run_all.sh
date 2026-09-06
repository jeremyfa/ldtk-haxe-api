#!/bin/bash
# Runs the rule engine determinism test on every available target and compares the outputs.
# Requires: haxe, node, hxnodejs and hxcpp (set HAXELIB_PATH if they live in a custom haxelib repo),
# and optionally dotnet 8 + hxcs for the C# target (pass --skip-cs to ignore it).
set -e
cd "$(dirname "$0")/../.."
mkdir -p tests/rules/bin

echo "== js"
haxe tests/rules/js.hxml > /dev/null

echo "== cpp"
haxe tests/rules/cpp.hxml > /dev/null

if [ "$1" != "--skip-cs" ]; then
	echo "== cs"
	haxe tests/rules/cs.hxml
	dotnet build tests/rules/cs/RulesDeterminismTest.csproj -c Release -o tests/rules/bin/cs/out --nologo -v q
	tests/rules/bin/cs/out/RulesDeterminismTest tests/rules/fixtures tests/rules/bin/out_cs.txt > /dev/null
fi

echo "== compare"
diff tests/rules/bin/out_js.txt tests/rules/bin/out_cpp.txt && echo "js == cpp"
if [ "$1" != "--skip-cs" ]; then
	diff tests/rules/bin/out_js.txt tests/rules/bin/out_cs.txt && echo "js == cs"
fi
grep "^RESULT" tests/rules/bin/out_js.txt
