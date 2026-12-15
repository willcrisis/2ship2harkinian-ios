#!/bin/bash
# Checks which save versions the iOS build accepts, using the real SaveManager_MigrateSave
# from the overlaid vendor tree. Optional arguments: save files that must be accepted.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/vendor/2ship2harkinian/mm/2s2h/SaveManager/SaveManager.cpp"
JSON="${NLOHMANN_INCLUDE:-$(brew --prefix nlohmann-json)/include}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

awk '/^const uint32_t CURRENT_SAVE_VERSION/{on=1} on{print} on&&/^int SaveManager_MigrateSave/{fn=1} fn&&/^}/{exit}' \
    "$SRC" > "$TMP/migrate.inc"
grep -q "SaveManager_MigrateSave" "$TMP/migrate.inc" || { echo "FATAL: SaveManager_MigrateSave not found" >&2; exit 1; }

cat > "$TMP/test.cpp" <<'CPP'
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <functional>
#include <unordered_map>
#include <nlohmann/json.hpp>
#define SPDLOG_ERROR(...) ((void)0)
#define SPDLOG_INFO(...) ((void)0)
#include "migrate.inc"
// The older migrations aren't under test.
#define STUB(n) void SaveManager_Migration_##n(nlohmann::json&) {}
STUB(1) STUB(2) STUB(3) STUB(4) STUB(5) STUB(6) STUB(7)

static void check(bool ok, const char* what) {
    printf("%s: %s\n", ok ? "ok" : "FAIL", what);
    if (!ok) exit(1);
}
static nlohmann::json save(int version) {
    return { { "version", version }, { "type", "2S2H_SAVE" },
             { "newCycleSave", { { "save", { { "day", 2 }, { "shipSaveInfo", { { "saveType", 0 } } } } } } } };
}
int main(int argc, char** argv) {
    auto j = save(7);
    check(SaveManager_MigrateSave(j) == 0 && j == save(7), "version 7 loads unchanged");
    j = save(8);
    check(SaveManager_MigrateSave(j) == 0, "version 8 (desktop) loads");
    check(j == save(7), "version 8 becomes version 7 with its data intact");
    j = save(9);
    check(SaveManager_MigrateSave(j) != 0, "unknown version 9 is still refused");
    j = save(8);
    j.erase("newCycleSave");
    check(SaveManager_MigrateSave(j) != 0, "version 8 without any save data is refused");
    for (int i = 1; i < argc; i++) {
        std::ifstream(argv[i]) >> j;
        auto before = j;
        check(SaveManager_MigrateSave(j) == 0 && j["version"] == 7, argv[i]);
        check(j["newCycleSave"] == before["newCycleSave"] && j["owlSave"] == before["owlSave"], "  data intact");
    }
}
CPP
c++ -std=c++20 -I"$TMP" -I"$JSON" "$TMP/test.cpp" -o "$TMP/test"
"$TMP/test" "$@"
