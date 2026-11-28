#!/bin/sh
usage="usage: tools/release.sh <version>"
about="Prepares a release of maneki-vfx on a clean tree, for maintainers. It refuses a dirty tree or a version
that is tagged or older than the current one, then:
  - checks CHANGELOG.md: a '## [<version>] - YYYY-MM-DD' section; for a minor release a '### Breaking' list or
    the words 'No breaking changes'; for a patch release no Breaking list, no rename and no changed default;
    every rename, removal and changed default the catalog records for this version, and every look change
    tests/compat/look-changes.json declares for it, named in the section;
  - sets the version in every copy (plugin.cfg, VERSION in maneki_vfx.gd, .claude-plugin/plugin.json, line 2 of
    skills/maneki-vfx/SOURCE, docs/index.html, metadata.version in SKILL.md if it has one) and the changelog's
    links, and writes gemini-extension.json with tools/gen_agents.gd;
  - freezes tests/compat/<version>/ with tools/compat_corpus.gd;
  - runs the unit tests, tests/scripts_test.sh, the generators' checks and a parse check of every script;
  - prints the commit, tag and push commands, in the order that never leaves SOURCE naming a missing tag.
It pushes nothing and tags nothing.
Exit: 0 ready to tag, 1 a check failed (the tree may hold the version bump; git checkout -- . undoes it), 2 could
not run."
case ${1:-} in
	-h | --help) printf '%s\n\n%s\n' "$usage" "$about"; exit 0 ;;
	"") printf '%s\n' "$usage" >&2; exit 2 ;;
esac

bumped=0
undo() {
	[ $bumped -eq 1 ] || return 0
	git checkout -q -- . && git clean -q -fd -- "tests/compat/$version" && printf 'release: the tree is back as it was before this run\n' >&2
}
die() { printf 'release: %s\n' "$*" >&2; undo; exit 2; }
fail() { printf 'release: FAIL %s\n' "$*" >&2; undo; exit 1; }
step() { printf '\n== %s\n' "$*"; }

root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root" || die "cannot enter $root"
. skills/maneki-vfx/scripts/lib.sh
version=${1#v}
case $version in
	[0-9]*.[0-9]*.[0-9]*) ;;
	*) die "$1 is not a version such as 0.2.1" ;;
esac
[ $# -eq 1 ] || die "one argument: the version"
command -v git >/dev/null 2>&1 && git rev-parse --git-dir >/dev/null 2>&1 || die "this is not a git checkout"
[ -z "$(git status --porcelain -- .)" ] || die "the tree has uncommitted changes; commit or discard them first:
$(git status --short -- . | head -n 20)"
git rev-parse -q --verify "refs/tags/v$version" >/dev/null && die "v$version is already tagged; a tag never moves"
GODOT=$(skills/maneki-vfx/scripts/godot.sh) || die "no Godot found; set GODOT_BIN"
current=$(mvfx_addon_version "$root")
[ "$(mvfx_vercmp "$version" "$current")" -ge 0 ] || die "$version is older than the current version $current"

previous=$(git tag -l 'v[0-9]*' | sed 's/^v//' | while read -r t; do
	if [ "$(mvfx_vercmp "$t" "$version")" -lt 0 ]; then printf '%s\n' "$t"; fi
done | awk -F. '{ printf "%09d %09d %09d %s\n", $1, $2, $3, $0 }' | sort | tail -n 1 | cut -d' ' -f4)
if [ -z "$previous" ]; then
	kind=first
elif [ "${previous%.*}" = "${version%.*}" ]; then
	kind=patch
else
	kind=minor
fi
step "maneki-vfx $current -> $version (${kind} release${previous:+ after $previous})"

step "CHANGELOG.md"
heading=$(grep -n "^## \[$version\] - [0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]\$" CHANGELOG.md | head -n 1)
[ -n "$heading" ] || fail "CHANGELOG.md has no '## [$version] - YYYY-MM-DD' section. Rename '## [Unreleased]' to it (the date is the day you tag), with its entries."
section=$(awk -v v="$version" '
	index($0, "## [" v "] - ") == 1 { keep = 1; next }
	keep && (/^## \[/ || /^\[[^]]*\]: /) { exit }
	keep { print }
' CHANGELOG.md)
printf '%s\n' "$section" | grep -q '[A-Za-z]' || fail "the $version section of CHANGELOG.md is empty"
breaking=$(printf '%s\n' "$section" | awk '/^### Breaking/ { b = 1; next } /^### / { b = 0 } b && /^- / { n++ } END { print n + 0 }')
case $kind in
	patch)
		[ "$breaking" -eq 0 ] && ! printf '%s\n' "$section" | grep -q '^### Breaking' ||
			fail "the $version section lists Breaking changes, which a patch release cannot have: release $(printf '%s\n' "$version" | awk -F. '{ print $1 "." $2 + 1 ".0" }') instead (or move them out)" ;;
	minor)
		[ "$breaking" -gt 0 ] || printf '%s\n' "$section" | grep -q 'No breaking changes' ||
			fail "a minor release lists its breaking changes: add '### Breaking' with one '- ' line per change and the edit to make, or write 'No breaking changes.' in the $version section" ;;
esac
records=""
if [ "$kind" != first ]; then
	records=$("$GODOT" --headless --path . --script res://tools/release_records.gd -- "$version" 2>/dev/null | grep '^record ')
fi
if [ "$kind" = patch ] && [ -n "$records" ]; then
	fail "a patch release cannot rename a field or change a default, and the catalog records these for $version:
$(printf '%s\n' "$records" | sed 's/^record [a-z]* /  /')"
fi
missing=""
old_ifs=$IFS
IFS='
'
for r in $records; do
	name=$(printf '%s\n' "$r" | cut -d' ' -f3)
	if ! printf '%s\n' "$section" | grep -F -q -- "$name"; then
		missing="$missing
  $(printf '%s\n' "$r" | cut -d' ' -f2-)"
	fi
done
IFS=$old_ifs
[ -z "$missing" ] || fail "the $version section must name each change the catalog or tests/compat/look-changes.json records for it:$missing"
echo "ok: $kind release; $breaking Breaking entries; $(printf '%s\n' "$records" | grep -c '^record ') recorded changes, each named"

step "version $version in every copy"
bumped=1
edit() {
	file=$1
	shift
	sed "$@" "$file" >"$file.release" && mv "$file.release" "$file" || die "cannot edit $file"
}
edit addons/maneki_vfx/plugin.cfg -e "s/^version=\".*\"/version=\"$version\"/"
edit addons/maneki_vfx/maneki_vfx.gd -e "s/^const VERSION := \".*\"/const VERSION := \"$version\"/"
edit .claude-plugin/plugin.json -e "s/^\(  \"version\": \)\"[^\"]*\"/\1\"$version\"/"
edit skills/maneki-vfx/SOURCE -e "2s/.*/v$version/"
edit docs/index.html -e "s/\(class=\"ver[^\"]*\">v\)[0-9][0-9.]*</\1$version</"
edit skills/maneki-vfx/SKILL.md -e "/^---\$/,/^---\$/s/^\(  *version: *\"\{0,1\}\)[0-9][0-9.]*/\1$version/"
url=$(sed -n 1p skills/maneki-vfx/SOURCE)
grep -q "^## \[Unreleased\]" CHANGELOG.md || edit CHANGELOG.md -e "s/^## \[$version\] - /## [Unreleased]\\
\\
## [$version] - /"
edit CHANGELOG.md -e "s#^\[Unreleased\]: .*#[Unreleased]: $url/compare/v$version...HEAD#"
if ! grep -q "^\[$version\]: " CHANGELOG.md; then
	if [ -n "$previous" ]; then link="$url/compare/v$previous...v$version"; else link="$url/releases/tag/v$version"; fi
	edit CHANGELOG.md -e "/^\[Unreleased\]: /a\\
[$version]: $link"
fi
"$GODOT" --headless --path . --script res://tools/gen_agents.gd >/dev/null 2>&1 || fail "tools/gen_agents.gd failed"
for f in addons/maneki_vfx/plugin.cfg addons/maneki_vfx/maneki_vfx.gd .claude-plugin/plugin.json skills/maneki-vfx/SOURCE docs/index.html gemini-extension.json; do
	grep -q "$version" "$f" || fail "$f does not carry $version after the edit"
done
git diff --stat -- . | sed 's/^/  /'

step "freeze tests/compat/$version"
out=$("$GODOT" --headless --path . --script res://tools/compat_corpus.gd -- "$version" 2>&1)
code=$?
printf '%s\n' "$out" | grep '^compat_corpus' | head -n 8
n=$(printf '%s\n' "$out" | grep -c '^compat_corpus: ERROR')
[ "$n" -gt 8 ] && echo "... $n errors in all"
[ $code -eq 0 ] && [ -f "tests/compat/$version/corpus.json" ] || fail "tools/compat_corpus.gd could not freeze tests/compat/$version (above)"

step "checks"
"$GODOT" --headless --path . --script res://addons/maneki_vfx/tools/gen_reference.gd -- --check 2>&1 | grep -E '^(stale|up to date)' | sed 's/^/  /'
"$GODOT" --headless --path . --script res://addons/maneki_vfx/tools/gen_reference.gd -- --check >/dev/null 2>&1 || fail "the field reference or the JSON Schema is stale: run addons/maneki_vfx/tools/gen_reference.gd and commit"
"$GODOT" --headless --path . --script res://tools/gen_agents.gd -- --check >/dev/null 2>&1 || fail "gen_agents.gd --check failed"
for f in skills/maneki-vfx/scripts/*.sh tests/*.sh tools/*.sh; do
	case $(head -n 1 "$f") in
		*bash*) bash -n "$f" ;;
		*) sh -n "$f" ;;
	esac || fail "$f does not parse"
done
echo "ok: generators current, scripts parse"
if command -v claude >/dev/null 2>&1; then
	claude plugin validate . --strict >/dev/null 2>&1 && echo "ok: claude plugin validate --strict" || fail "claude plugin validate . --strict failed"
fi
log=$(mktemp "${TMPDIR:-/tmp}/mvfx-release.XXXXXX") || die "cannot make a temp file"
"$GODOT" --headless --path . --script res://tests/run_tests.gd >"$log" 2>&1
code=$?
grep '^FAIL' "$log" | cut -c 1-300 | head -n 20 | sed 's/^/  /'
grep -E '^[0-9]+ passed' "$log" | sed 's/^/  /'
rm -f "$log"
[ $code -eq 0 ] || fail "the unit tests failed"
sh tests/scripts_test.sh >"${TMPDIR:-/tmp}/mvfx-release-scripts.txt" 2>&1 || fail "tests/scripts_test.sh failed: see ${TMPDIR:-/tmp}/mvfx-release-scripts.txt"
tail -n 1 "${TMPDIR:-/tmp}/mvfx-release-scripts.txt" | sed 's/^/  scripts: /'

notes="${TMPDIR:-/tmp}/maneki-vfx-$version-notes.md"
printf '%s\n' "$section" | sed '/./,$!d' >"$notes"
step "ready: nothing was committed, tagged or pushed"
cat <<EOF
Still by hand: the render smoke (tests/render_smoke.sh, opens windows) and the install check in an empty
project (docs/development.md, Releasing). Then, from this release branch:

  git add -A . && git commit -m "maneki-vfx $version"
  git tag -a v$version -m "maneki-vfx $version"
  git push --atomic origin HEAD:main v$version

The atomic push moves main and creates the tag together, so SOURCE never names a tag that is not there. If main
moved since this branch left it, the push is refused: merge main in, then run this script again.
Then publish the release from the tag, with the changelog section as its notes:

  gh release create v$version --title "maneki-vfx $version" --notes-file $notes
EOF
