#!/bin/sh
usage="usage: tests/scripts_test.sh   (from the repository root; GODOT_BIN picks the Godot binary)"
about="Runs the skill's install, update and migration scripts on a scratch Godot project, headless: a fresh
install, an update to a fake newer release that renames a field and changes a default, the migration it
suggests, a refused downgrade, a downgrade that pins, the pin, and the version notice. Prints ok or FAIL per
check and a summary. Exit: 0 every check passed, 1 a check failed, 2 could not run."
case ${1:-} in -h | --help) printf '%s\n\n%s\n' "$usage" "$about"; exit 0 ;; esac

root=$(cd "$(dirname "$0")/.." && pwd -P)
S="$root/skills/maneki-vfx/scripts"
GODOT=$("$S/godot.sh") || exit 2
export GODOT_BIN="$GODOT"
work=$(mktemp -d "${TMPDIR:-/tmp}/mvfx-scripts.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT
game="$work/game"
version=$(sed -n 's/^const VERSION := "\(.*\)".*/\1/p' "$root/addons/maneki_vfx/maneki_vfx.gd")
next=$(printf '%s\n' "$version" | awk -F. '{ print $1 "." $2 + 1 ".0" }')

passed=0
failed=0
ok() { passed=$((passed + 1)); printf 'ok %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/     /' | head -n 30; }
check() {
	name=$1
	shift
	if "$@"; then ok "$name"; else bad "$name" "$out"; fi
}
has() { printf '%s\n' "$out" | grep -F -q -- "$1"; }
run() { out=$("$@" 2>&1); code=$?; }

mkdir -p "$game/vfx"
game=$(cd "$game" && pwd -P)
printf 'config_version=5\n\n[application]\n\nconfig/name="scripts test"\n' >"$game/project.godot"
printf '.godot/\n' >"$game/.gitignore"
cat >"$game/vfx/hit.vfx.json" <<'EOF'
{
  "format": "maneki-vfx/0",
  "space": "3d",
  "duration": 0.5,
  "layers": [
    { "type": "burst", "id": "sparks", "count": 12, "turbulence": 4, "lifetime": [0.2, 0.3] },
    { "type": "screen_flash", "mode": "impact", "life": 0.05 }
  ],
  "events": [ { "type": "hit_stop", "at": 0.0 } ]
}
EOF

printf '{ "space": "3d", "duration": 0.5, "layers": [ { "type": "sprite", "material": {} } ] }\n' >"$game/vfx/plain.vfx.json"

run "$S/install-addon.sh" --project "$game" --from "$root"
check "a fresh install exits 0" [ $code -eq 0 ]
check "and names the version it installed" has "installed addons/maneki_vfx (version $version)"
check "and suggests the .gitignore lines" has ".maneki-vfx/ (renders and backups) and project.godot.maneki-vfx.bak"
check "the addon carries its scripts' .uid files" [ -f "$game/addons/maneki_vfx/maneki_vfx.gd.uid" ]
check "and the changelog it came with" [ -f "$game/addons/maneki_vfx/CHANGELOG.md" ]
uid_before=$(cat "$game/addons/maneki_vfx/maneki_vfx.gd.uid")
printf '[remap]\n\nimporter="texture"\nuid="uid://keepme"\n' >"$game/addons/maneki_vfx/textures/flipbooks/fire_loop_8x8.png.import"

run "$S/install-addon.sh" --project "$game" --from "$root" --update
check "--update with the same version changes nothing" has "nothing to update"

"$GODOT" --headless --path "$root" --script res://tests/lib/fake_release.gd -- "$work/up" "$next" >/dev/null 2>&1
check "a fake $next to update to" [ -f "$work/up/addons/maneki_vfx/maneki_vfx.gd" ]
chmod +x "$work/up/skills/maneki-vfx/scripts/"*.sh

run "$S/install-addon.sh" --project "$game" --from "$work/up"
check "without --update an installed addon is left alone" has "Left as it is; pass --update"

run "$S/install-addon.sh" --project "$game" --from "$work/up" --update
check "--update exits 0" [ $code -eq 0 ]
check "it shows both versions" has "maneki-vfx $version -> $next"
check "and the changelog between them" has "## [$next] - 2026-12-01"
check "and says Breaking entries are there" has "list Breaking changes"
check "the old addon is backed up" [ -f "$game/.maneki-vfx/backup/maneki_vfx-$version/maneki_vfx.gd" ]
check "where Godot does not import it" [ -f "$game/.maneki-vfx/backup/.gdignore" ]
check "the new addon is in place" grep -q "const VERSION := \"$next\"" "$game/addons/maneki_vfx/maneki_vfx.gd"
check "Godot's import file is kept, with its uid" grep -q 'uid://keepme' "$game/addons/maneki_vfx/textures/flipbooks/fire_loop_8x8.png.import"
check "a script's .uid is unchanged" [ "$(cat "$game/addons/maneki_vfx/maneki_vfx.gd.uid")" = "$uid_before" ]
check "the migration check names the renamed field" has "layers[0].turbulence: renamed \"turbulence\" to \"churn\""
check "and the default that changed" has "events[0].duration: set \"duration\" to 0.06"
check "and prints the command that fixes both" has "migrate.sh --project $game --write --from $version $game"
check "the update records the release it replaced" [ "$(cat "$game/addons/maneki_vfx.updated-from" 2>/dev/null)" = "$version" ]

run "$S/validate.sh" --project "$game" "$game/vfx/hit.vfx.json"
check "before migrating, the old name still validates" [ $code -eq 0 ]
check "with a warning that names the new one" has "\"turbulence\" was renamed \"churn\""
check "whose advice carries the release the project was updated from" has "it takes --from $version"
check "and a notice that the files are not migrated yet" has "notice: this project's addon was updated from maneki-vfx $version"
check "and a notice that the addon is newer than the skill" has "notice: the project's addon is $next, newer than this skill ($version)"
run "$S/validate.sh" --project "$game" "$game/vfx/hit.vfx.json"
if has "notice: the project's addon is"; then bad "the version notice shows once per version pair, not on every run" "$out"; else ok "the version notice shows once per version pair, not on every run"; fi

run "$S/migrate.sh" --project "$game" --check --from "$version" "$game"
check "migrate.sh --check exits 1 while a file would change" [ $code -eq 1 ]
run "$S/migrate.sh" --project "$game" --write "$game/vfx/plain.vfx.json"
check "migrate.sh --write on one file, with no --from, takes the recorded release" has "--from $version, the release this project's addon was updated from"
check "and keeps the record, since the project is not done" [ -f "$game/addons/maneki_vfx.updated-from" ]
run "$S/migrate.sh" --project "$game" --write "$game"
check "migrate.sh --write exits 0" [ $code -eq 0 ]
check "the file has the new name" grep -q '"churn": 4' "$game/vfx/hit.vfx.json"
check "and keeps the old timing" grep -q '"at": 0.0, "duration": 0.06' "$game/vfx/hit.vfx.json"
check "the whole project migrated removes the record" [ ! -f "$game/addons/maneki_vfx.updated-from" ]
run "$S/validate.sh" --project "$game" "$game/vfx/plain.vfx.json"
if has "are not migrated yet"; then bad "and the notice goes with it" "$out"; else ok "and the notice goes with it"; fi
cp "$game/vfx/plain.vfx.json" "$work/late.vfx.json"
run "$S/migrate.sh" --project "$game" --write "$work/late.vfx.json"
check "with no record and no --from, --write is refused" [ $code -eq 2 ]
check "naming the changed default and --from" has "events.hit_stop.duration (since $next)"
run "$S/migrate.sh" --project "$game" --check --from "$version" "$game"
check "a second run finds nothing" [ $code -eq 0 ]

run "$S/install-addon.sh" --project "$game" --from "$root" --update
check "going back without --allow-downgrade is refused" [ $code -eq 2 ]
check "saying why" has "older than the project's $next"
check "and the addon is untouched" grep -q "const VERSION := \"$next\"" "$game/addons/maneki_vfx/maneki_vfx.gd"

run "$S/install-addon.sh" --project "$game" --from "$game/.maneki-vfx/backup/maneki_vfx-$version" --allow-downgrade
check "going back to the backup works" [ $code -eq 0 ]
check "it shows what is left behind" has "what you leave behind by going back to $version"
check "the backup's .gdignore does not come along" [ ! -f "$game/addons/maneki_vfx/.gdignore" ]
check "a downgrade pins the project" [ "$(cat "$game/addons/maneki_vfx.pin" 2>/dev/null)" = "$version" ]

rm -f "$game/.maneki-vfx/version-notice"
run "$work/up/skills/maneki-vfx/scripts/validate.sh" --project "$game" "$game/vfx/plain.vfx.json"
if [ $code -eq 0 ] && ! has "notice:"; then ok "a pinned project gets no notice from a newer skill"; else bad "a pinned project gets no notice from a newer skill" "$out"; fi
run "$work/up/skills/maneki-vfx/scripts/validate.sh" --project "$game" "$game/vfx/hit.vfx.json"
check "but a file that fails (it uses $next's name) brings the notice back" has "notice: the project's addon is pinned to $version"
run "$S/install-addon.sh" --project "$game" --from "$work/up" --update
check "a pinned project refuses --update" [ $code -eq 2 ]
check "naming the pin" has "pinned to maneki-vfx $version"
run "$S/install-addon.sh" --project "$game" --from "$work/up" --update --unpin
check "--unpin lets it through" [ $code -eq 0 ]
run "$S/install-addon.sh" --project "$game" --from "$root" --allow-downgrade
run "$S/install-addon.sh" --project "$game" --unpin
rm -f "$game/.maneki-vfx/version-notice"
run "$work/up/skills/maneki-vfx/scripts/validate.sh" --project "$game" "$game/vfx/plain.vfx.json"
check "unpinned, a newer skill says the addon is older and how to update it" has "notice: the project's addon is $version, older than this skill ($next)"
check "naming --update and --pin" has "--update. To stay on $version"
run "$work/up/skills/maneki-vfx/scripts/install-addon.sh" --project "$game" --update
check "--update from the newer skill's own repository works" has "maneki-vfx $version -> $next"
check "and removes the pin" [ ! -f "$game/addons/maneki_vfx.pin" ]
check "a second backup does not overwrite the first" [ -d "$game/.maneki-vfx/backup/maneki_vfx-$version-2" ]

. "$S/lib.sh"
for case in "0.2.0 0.2.0 0" "0.2.0 0.3.0 -1" "0.10.0 0.9.9 1" "v1.0.0 0.99.0 1" "0.2 0.2.0 0"; do
	set -- $case
	got=$(mvfx_vercmp "$1" "$2")
	out="mvfx_vercmp $1 $2 gave $got"
	check "mvfx_vercmp $1 $2 is $3" [ "$got" = "$3" ]
done

printf '%d passed, %d failed\n' "$passed" "$failed"
[ $failed -eq 0 ]
