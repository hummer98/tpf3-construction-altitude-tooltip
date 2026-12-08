# Construction Altitude Tooltip (Transport Fever 3)

[日本語は下にあります](#日本語)

While you place a building (stations, depots and other constructions,
templates included), the cursor tooltip shows the altitude of the placement
point, below the cost. While you drag a road or a track, it shows the
altitude of the end you are dragging (this can be switched off in the mod
settings).

## Features

- Altitude of the placement point, one decimal, in the game's own altitude
  format.
- Follows the **Height** slider: raising or lowering the building changes
  the value.
- The tooltip label is translated into all 13 languages of the game, and the
  mod description has a section for each.

## Where it shows, and where it doesn't

- Shows while placing buildings: stations, depots and other constructions,
  templates included. Single-object asset brush placement may show it too.
- For a template with several buildings, the position of one of them is
  used.
- Shows while building roads and tracks: the altitude of the dragged end.
- Terrain and the other tools are not changed. Station modules and the town
  builder show no altitude.

## Settings

- **Road/track altitude** (Show / Hide, default Show): the line for roads
  and tracks. Buildings always get theirs.
- With Track & Road Build Info (or another mod that shows a height for
  roads and tracks), set this to **Hide**, or set that mod's **Height**
  setting to **No**, so the tooltip does not show two height lines.

## Compatibility

- GUI only: it changes no save data, so it can be added to or removed from a
  running save at any time.
- Adds one line to the tooltip; lines that the game or other mods add (for
  example the reputation line) stay.

## Install

- mod.io: <https://mod.io/g/transportfever3/m/construction-altitude-tooltip> (or subscribe in the game's mod hub).
- Manually: the game loads a local mod only from a folder named exactly
  `hummer_construction_altitude_tooltip_1` inside
  `<Steam>/userdata/<your id>/3493540/local/mods/`.
  - From the release zip: create that folder and extract the zip **into**
    it (the zip has no top folder of its own).
  - From GitHub: `git clone https://github.com/hummer98/tpf3-construction-altitude-tooltip.git hummer_construction_altitude_tooltip_1`
    inside `local/mods/` (a different folder name will not load).
  - Then enable the mod in the game.

## Development

The code is plain Lua (`content/gui/`):

| File | Role |
|---|---|
| `cht_proposal.script.lua` | The line (which origin or which road/track end, text) and, for build 40456, the script the action names in `getProposalStringsScript`; its only global is the `data()` the engine reads it by |
| `cht.script.lua` | Wraps `construction_react_util.getActionParams`: adds the line through the action's `getProposalStringsFn` (40444) or puts our script's name in `getProposalStringsScript` (40456) |
| `cht.res.lua` | Hook run at UI start-up |
| `_metadata/modinfo.json` | Name, summary and description for the game's mod list and the in-game mod.io upload. The game shows one text for all languages, so the name is in English only (at most 50 characters for mod.io), the summary is "English / 日本語" and the description has a section per language |
| `_metadata/0.png` | Cover image (required by the in-game uploader, also shown in the mod list) |
| `docs/modio_description.md` | The same description for the mod.io web page |
| `docs/release.md` | Versions and the release steps (Japanese) |
| `VERSION` | The version (`MAJOR.MINOR.PATCH`); `mod.json`'s revision is MAJOR * 10000 + MINOR * 100 + PATCH |
| `CHANGELOG.md` | Changes per version ([Keep a Changelog](https://keepachangelog.com/en/1.1.0/)); new ones go under `## [Unreleased]` |

Tests run offline with LuaJIT and stub the game API:

```sh
luajit tests/run.lua
```

`python3 tools/package.py` runs the tests and builds
`dist/hummer_construction_altitude_tooltip_1.zip` with only the files the
game needs (no `.git`, tests or tools). LICENSE stays out too: the game's mod
validation rejects files without an allowed extension, so the mod
description states the licence and links here instead.

Versions and releases ([docs/release.md](docs/release.md)): write each
change under `## [Unreleased]` in `CHANGELOG.md`. To release, in a
development clone (not the copy in `local/mods/`), run
`python3 tools/release.py patch|minor|major|X.Y.Z` (`--dry-run` first). It
writes `VERSION`, the revision and the changelog section, runs the tests,
commits `Release vX.Y.Z`, tags `vX.Y.Z`, builds
`dist/hummer_construction_altitude_tooltip-vX.Y.Z.zip` and, with the
`github` remote, pushes the branch and that tag and creates the GitHub
release with the section as its notes. The tests fail when `VERSION`, the
revision and the changelog disagree.

To publish a release on mod.io, with the game stopped, pull it into the
copy in `local/mods/` and run `python3 tools/stage.py` there. It runs the
same checks, refuses uncommitted changes or an unraised revision, and
rebuilds the game's staging copy
(`local/staging_area/hummer_construction_altitude_tooltip_1`) while keeping
the `_metadata/mod.io_fileid.txt` the game wrote at the first upload, which is
what makes the upload update this mod instead of creating a new one. Then in
the game: MOD hub > My mods > Revalidate > Update. `--keep-revision` allows
a metadata-only update; `--first-upload` stages a mod not yet on mod.io.
Tool tests: `python3 -m unittest discover -s tests`.

## License

[MIT](LICENSE) © 2026 hummer

---

## 日本語

# 建設時の標高表示（Transport Fever 3）

建造物（駅などの建物やテンプレート）を配置するとき、マウスのヒントのコストの下に、配置する場所の標高を表示します。道路と線路を引いているときは、引いている先の端の標高を表示します（MOD の設定で非表示にできます）。

### 機能

- 配置する場所の標高を、ゲームの標高の書式で小数1桁で表示します。
- 「高度」スライダーに従います。建物を上げ下げすると値も変わります。
- ツールチップのラベルはゲームの全13言語に翻訳済みで、Modの説明文も言語ごとの段落があります。

### 表示される場面・されない場面

- 表示される：建造物（駅などの建物やテンプレート）の配置。アセットブラシの単体配置でも表示されることがあります。
- 複数の建物を含むテンプレートでは、そのうち1つの位置を使います。
- 表示される：道路と線路の建設。引いている先の端の標高を表示します。
- 地形などのほかのツールは変わりません。駅モジュールと町ビルダーでは表示されません。

### 設定

- **道路・線路の標高**（表示／非表示、初期設定は表示）：道路と線路の行です。建造物の行はいつも表示されます。
- Track & Road Build Info（または道路・線路の高さを表示するほかの MOD）と併用するときは、この設定を**非表示**にするか、その MOD の設定の**高さ**を**いいえ**にしてください。ヒントに高さの行が 2 つ並ばなくなります。

### 互換性

- GUI だけの Mod で、セーブデータを変更しません。プレイ中のセーブにいつでも追加・削除できます。
- ヒントに1行足すだけで、ゲームや他の Mod が足す行（評判の行など）はそのまま残ります。

### 導入

- mod.io：<https://mod.io/g/transportfever3/m/construction-altitude-tooltip>（ゲーム内の MODハブからも購読できます）
- 手動：ゲームは `<Steam>/userdata/<ID>/3493540/local/mods/` の中の、
  名前がちょうど `hummer_construction_altitude_tooltip_1` のフォルダからだけ読み込みます。
  - リリースの zip から：そのフォルダを作り、その**中に** zip を展開します（zip には外側のフォルダがありません）。
  - GitHub から：`local/mods/` の中で `git clone https://github.com/hummer98/tpf3-construction-altitude-tooltip.git hummer_construction_altitude_tooltip_1` とします（別のフォルダ名では読み込まれません）。
  - そのあとゲーム内で有効にします。

### ライセンス

[MIT](LICENSE) © 2026 hummer
