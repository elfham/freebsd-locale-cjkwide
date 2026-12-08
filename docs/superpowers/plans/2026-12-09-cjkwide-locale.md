# @cjkwide locale Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** EA=A の文字を 2 桁幅とする `@cjkwide` locale を生成、検証、インストールできるようにする。

**Architecture:** Perl スクリプトがインストール済みの `C.UTF-8/LC_CTYPE` の幅ビットだけを書き換える。Makefile が locale の木を組み立て、C の小プログラムと Perl の TAP テストが libc 経由で検証する。

**Tech Stack:** Perl 5 (標準モジュールのみ)、FreeBSD make(1)、/bin/sh、cc(1)、prove(1)

**Spec:** `docs/superpowers/specs/2026-12-09-cjkwide-locale-design.md`

## Global Constraints

- 規則: 現行の幅が 1 で、かつ `\p{EA=A}` なら 2。PUA を含む。それ以外は変えない。
- `/usr/src` と `localedef` を使わない。文字数をコードやテストに埋め込まない。
- 既存の locale ファイルを変更しない。`install`/`deinstall` は X11 のファイルに触れない。
- 対象言語: `ja_JP ko_KR zh_CN zh_TW zh_HK`。
- テストは root 不要。実システムへの `make install` と `make install-x11` は利用者が行う。
- `PATH_LOCALE` は検証用 C プログラムにだけ渡す (make や perl 全体に export しない)。
- git リポジトリではないため、コミットの手順はない。

## Review Focus

1. インストール済みの状態での再 `install`: 成功し、結果は 1 回目と同じ (Task 3)。
2. `deinstall` 時に利用者のファイルがある: そのファイルとディレクトリを残す (Task 3)。
3. `locale.alias` がない、または末尾に改行がない: 前者は失敗して何も作らず、後者は既存の最終行を壊さない (Task 3)。
4. 元の locale がない: 壊れた symlink を作らず `make` が失敗する (Task 2)。
5. 変換の出力先に古いファイルがある状態で失敗: 古い出力を成功と誤認させない (Task 1)。

## Files

| ファイル | 役割 |
|---|---|
| `mkcjkwide.pl` | LC_CTYPE の変換 |
| `Makefile` | 生成、テスト、インストール |
| `x11alias.sh` | `locale.alias` の追記と削除 |
| `t/ctypedump.c` | libc から見た文字属性の出力 |
| `t/01-convert.t` | 変換の異常系 |
| `t/02-ctype.t` | 全コードポイントと locale の読み込み |
| `t/03-install.t` | install/deinstall と X11 の別名 |

---

### Task 1: 変換スクリプト

**Files:** Create `mkcjkwide.pl`; Test `t/01-convert.t`

**Interfaces:**
- Produces: `perl mkcjkwide.pl INPUT OUTPUT`。成功時は終了コード 0。失敗時は stderr に `mkcjkwide: <理由>` を出して非 0、OUTPUT は存在しない (古いものも消す)。INPUT と OUTPUT が同一ファイルなら、消さずに失敗する。

- [ ] **Step 1: 失敗するテストを書く**

`/usr/share/locale/C.UTF-8/LC_CTYPE` を raw で読み、1 か所ずつ壊した入力を `File::Temp` の一時ディレクトリに作る。各入力で、終了コードが非 0、stderr が `/^mkcjkwide: /`、OUTPUT (事前に `"stale"` を書いておく) が存在しないことを確認する。

| テスト名 | 壊し方 |
|---|---|
| `bad magic` | 先頭を `RuneMag9` に |
| `bad encoding` | オフセット 8 を `EUC-JP\0` に |
| `truncated header` | 先頭 100 バイトだけ |
| `truncated ranges` | 末尾 4 バイトを削除 |
| `trailing garbage` | 末尾に 4 バイト追加 |
| `negative count` | オフセット 3112 を -1 に |
| `variable part` | オフセット 3124 を 4 にし、末尾に 4 バイト追加 |
| `type array` | オフセット 3136 (最初の範囲の map) を 0 に |
| `unsorted ranges` | オフセット 3128 と 3140 の 12 バイトずつを交換 |
| `nothing to change` | 正常に変換した出力を再び入力にする |

加えて `same file` (入力のコピーを INPUT と OUTPUT の両方に渡すと非 0 で、内容は不変) と `valid input` (終了コード 0、小文字・大文字の表と範囲表が入力とバイト単位で一致)。

- [ ] **Step 2: 失敗を確認** — Run: `prove t/01-convert.t` / Expected: `mkcjkwide.pl` がなく FAIL

- [ ] **Step 3: `mkcjkwide.pl` を実装**

形式と定数は spec の「LC_CTYPE の形式」「幅の読み書き」に従う。整数は `l<`/`L<`、ファイルは `:raw`。範囲は `min <= max`、前の範囲の `max < min`、`0x100 <= min`、`max <= 0x10FFFF` を検査する。出力は `OUTPUT.tmp.$$` に書いて rename し、モードは 0444。

- [ ] **Step 4: 成功を確認** — Run: `prove t/01-convert.t` / Expected: `All tests successful.`

### Task 2: locale の生成と libc による検証

**Files:** Create `Makefile`, `t/ctypedump.c`, `t/02-ctype.t`

**Interfaces:**
- Consumes: Task 1 の `mkcjkwide.pl`
- Produces:
  - Make 変数 `LOCALEDIR?=/usr/share/locale` (入力元)、`BUILDDIR?=build`、`LANGS=ja_JP ko_KR zh_CN zh_TW zh_HK`
  - `${BUILDDIR}/locale/` に 6 ディレクトリ。`make test` は `all` とテスト用の木を作り `prove t/` を実行
  - `${BUILDDIR}/testroot/`: `locale/` を `cp -RP` したものと、`C.UTF-8` および元の 5 locale への絶対 symlink (相対 symlink を解決させるため、実体のコピーが必要)
  - `${BUILDDIR}/ctypedump ctype NAME`: `setlocale(LC_CTYPE, NAME)` 後、U+0000..10FFFF を 1 行ずつ `<16進> <幅> <lower> <upper> <12分類の0/1列>` で出力
  - `${BUILDDIR}/ctypedump load CATEGORY NAME`: CATEGORY は `LC_ALL` か `LC_CTYPE`。成功時に CODESET を出力。`setlocale` の失敗はいずれも終了コード 1

- [ ] **Step 1: `t/ctypedump.c` と失敗するテスト `t/02-ctype.t` を書く**

`PATH_LOCALE` を `build/testroot` にして `ctypedump` を呼ぶ。`C.UTF-8` と `C.UTF-8@cjkwide` の出力を読み、次を確認する (全文字分は不一致を集め、1 つの assertion で 0 件を確認)。

```perl
my $want = ($old_w == 1 && chr($cp) =~ /\p{EA=A}/) ? 2 : $old_w;
# 幅が $want と一致、lower/upper/分類は旧と一致、行数は 0x110000
my %rep = (0x00A1=>2, 0x03B1=>2, 0x2460=>2, 0x2500=>2, 0xE000=>2,
           0x0041=>1, 0x3042=>2, 0x0300=>0);
```

- 言語別の 5 つ: `load LC_ALL <lang>.UTF-8@cjkwide` が `UTF-8` を出力。`ja_JP` は `ctype` でも U+03B1 の幅が 2。
- `load LC_CTYPE C.UTF-8@cjkwide` が `UTF-8` を出力。
- `build/locale` の言語別 symlink の先が spec と一致。
- `missing source locale`: `C.UTF-8` だけの `LOCALEDIR` と一時 `BUILDDIR` での `make all` が非 0。

- [ ] **Step 2: 失敗を確認** — Run: `prove t/02-ctype.t` / Expected: build がなく FAIL

- [ ] **Step 3: `Makefile` の `all` `test` `clean` を実装**

`all` は symlink を作る前に、元の各カテゴリのファイルの存在を調べる。`C.UTF-8@cjkwide/LC_CTYPE` は入力の `LC_CTYPE` と `mkcjkwide.pl` に依存させる。再実行しても symlink が入れ子にならないよう `ln -sfh` を使う。

- [ ] **Step 4: 成功を確認** — Run: `make clean test` / Expected: `All tests successful.`

### Task 3: インストールと X11 の別名

**Files:** Modify `Makefile`; Create `x11alias.sh`; Test `t/03-install.t`

**Interfaces:**
- Consumes: Task 2 の `${BUILDDIR}/locale/`、`LANGS`
- Produces:
  - `make install|deinstall DESTDIR=...` — 対象は `${DESTDIR}/usr/share/locale` (入力元の `LOCALEDIR` とは別)
  - `make install-x11|deinstall-x11 DESTDIR=...` — 対象は `X11ALIAS?=${DESTDIR}/usr/local/lib/X11/locale/locale.alias`
  - `sh x11alias.sh add|remove FILE LANG...`

- [ ] **Step 1: 失敗するテスト `t/03-install.t` を書く**

一時 `DESTDIR` を使う。

- `install`: 6 ディレクトリがあり、`LC_CTYPE` の実体が `build/` と同一、symlink 先も同一。`locale.alias` は不変。
- `install twice`: 2 回目も成功し、`find` の一覧と symlink 先が同じ。
- `deinstall`: 6 ディレクトリが消え、事前に置いた `ja_JP.UTF-8/LC_TIME` は残る。2 回目の `deinstall` も成功。
- `deinstall keeps foreign file`: `ja_JP.UTF-8@cjkwide/mine` を置くと、それだけが残る。
- `install-x11`: 言語別に次の 2 行 (区切りはタブ 1 つ) が 1 回ずつある。2 回実行しても同じ。`deinstall-x11` で元とバイト単位で一致。

```
ja_JP.UTF-8@cjkwide	ja_JP.UTF-8
ja_JP.UTF-8@cjkwide:	ja_JP.UTF-8
```

- `no trailing newline`: 末尾に改行のない `locale.alias` でも、既存の最終行が独立した行として残る (`deinstall-x11` 後は改行が付いてよい)。
- `missing locale.alias`: `install-x11` は非 0 でファイルを作らない。`deinstall-x11` は何もせず成功。

- [ ] **Step 2: 失敗を確認** — Run: `make all && prove t/03-install.t` / Expected: ターゲットがなく FAIL

- [ ] **Step 3: 実装**

`deinstall` は `install` が置いた名前を列挙して `rm -f` し、`rmdir` は空のときだけ行う (`rm -r` は使わない)。一般ユーザーでもテストできるよう、所有者の指定は root のときだけ付ける。`x11alias.sh` は完全一致の行だけを扱い、一時ファイルに作ってから `cat` で書き戻して所有者とモードを保つ。

- [ ] **Step 4: 全体の成功を確認** — Run: `make clean test` / Expected: `All tests successful.`

- [ ] **Step 5: 実システムが不変であることを確認** — Run: `ls /usr/share/locale | grep cjkwide` / Expected: 出力なし
