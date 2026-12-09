# FreeBSD 用 @cjkwide locale 設計

## 目的

East Asian Width が Ambiguous (EA=A) の文字を 2 桁幅として扱う UTF-8 locale を
FreeBSD に追加する。名前は Cygwin に合わせて修飾子 `@cjkwide` とする。

成功条件:

- `LC_CTYPE=ja_JP.UTF-8@cjkwide` で、対象文字の `wcwidth()` が 2 を返す。
- 対象文字の幅以外は、現行の `C.UTF-8` と全コードポイントで一致する。
- 既存の locale ファイルを変更しない。

## 対象 locale

| 名前 | 内容 |
|---|---|
| `C.UTF-8@cjkwide` | `LC_CTYPE` の実体のみ。`LC_CTYPE` 専用 |
| `ja_JP.UTF-8@cjkwide` | 下記の symlink |
| `ko_KR.UTF-8@cjkwide` | 同上 |
| `zh_CN.UTF-8@cjkwide` | 同上 |
| `zh_TW.UTF-8@cjkwide` | 同上 |
| `zh_HK.UTF-8@cjkwide` | 同上 |

libc の既定の検索先である `/usr/share/locale` に置く。言語別 locale はすべて相対 symlink:

    LC_CTYPE -> ../C.UTF-8@cjkwide/LC_CTYPE
    LC_COLLATE, LC_MESSAGES, LC_MONETARY, LC_NUMERIC, LC_TIME
             -> ../<元の locale>/<カテゴリ>

## 幅の規則

入力は稼働中の `/usr/share/locale/C.UTF-8/LC_CTYPE`。
**幅が 1 で、かつ Perl の `\p{EA=A}` に一致する文字を幅 2 にする。**

| EA=A の文字 | 現在 | 変更後 | 文字数 (15.1-RELEASE-p8, Perl 5.42) |
|---|---|---|---|
| 一般の文字 | 1 | 2 | 902 |
| 私用領域 (PUA) | 1 | 2 | 137,468 |
| 結合文字 | 0 | 0 | 368 |
| U+00AD | -1 | -1 | 1 |

文字数は参考値であり、スクリプトやテストに埋め込まない。EA=A の判定は実行する Perl の
Unicode 版に従う。OS 側より古い場合、新しい文字は現行の幅のままになる。

## 生成方法

`/usr/src` と `localedef` は使わず、インストール済みの LC_CTYPE を書き換える。
ソースの版が稼働中の系とずれると、文字分類まで変わってしまうため
(手元では src が 15.0-p2、系が 15.1-p8 で、約 1 万文字に差があった)。

### LC_CTYPE の形式

`lib/libc/locale/runefile.h` の `_FileRuneLocale`。整数は 32 bit、amd64 ではリトルエンディアン。

| オフセット | 内容 |
|---|---|
| 0 | マジック `RuneMag1` (8 バイト) |
| 8 | エンコーディング名 (32 バイト) |
| 40 | U+0000..00FF の属性、小文字、大文字の表 (各 256 個) |
| 3112 | 属性、小文字、大文字の各範囲数、可変長部の長さ (4 個) |
| 3128 | 属性、小文字、大文字の範囲表。各要素は `min, max, map` |

### 幅の読み書き

libc の `__wcwidth()` と同じ判定を使う。

- `属性 & 0xe0000000` が 0 以外なら、`(属性 & 0xe0000000) >> 30` が幅。
- 0 なら、print ビット (`_CTYPE_R` = 0x00040000) があれば 1、なければ -1。
- 幅 2 にするには `(属性 & ~0xe0000000) | 0x80000000` とする。

### 変換スクリプト `mkcjkwide.pl`

入力ファイルと出力ファイルを引数に取る。

1. 入力を検査して読む。
2. U+0000..00FF は表の値を直接書き換える。
3. U+0100 以上は属性の範囲を展開し、規則を適用して、隣接する同一属性の範囲を結合する。
4. 属性の範囲数を更新する。小文字・大文字の表と範囲表はそのまま写す。

### エラー処理

次のいずれかなら、メッセージを出して非 0 で終了し、出力ファイルを残さない。

- マジックが `RuneMag1` でない、またはエンコーディングが `UTF-8` でない。
- ファイルサイズがヘッダの範囲数から求めた値と一致しない。
- 可変長部の長さが 0 でない、または `map` が 0 の属性範囲 (属性配列) がある。
- 属性の範囲が昇順でない、または重なっている。
- 規則に一致する文字が 1 つもない。

出力は一時ファイルに書き、成功時に rename する。

## Makefile

FreeBSD の make(1) 用。`DESTDIR` に対応する。

| ターゲット | 内容 |
|---|---|
| `all` (既定) | `BUILDDIR` (既定は `build/`) に locale 一式を生成 |
| `test` | `BUILDDIR` を検証。root 不要 |
| `install` | 上の 6 ディレクトリを `/usr/share/locale` に追加 |
| `deinstall` | `install` が追加したファイルと symlink、空になったディレクトリだけを削除 |
| `check-installed` | インストール済みの `LC_CTYPE` が、いまの `C.UTF-8` から作ったものと同じか確認。root 不要 |
| `install-x11` | Xlib の別名を追記 |
| `deinstall-x11` | 追記した別名だけを削除 |
| `clean` | `BUILDDIR` を削除 |

`install` と `deinstall` は X11 のファイルに触れない。

### 作り直しの判定

出力は `C.UTF-8` の内容と Perl の Unicode データで決まるが、OS や Perl を更新しても
ファイルの時刻がそれに沿って新しくなるとは限らない。そこで、`C.UTF-8` の SHA-256 と
Perl の Unicode の版を組にしたキーを `BUILDDIR/key` に記録し、make のたびに比べる。
異なれば変換し直す。そのため OS の更新後も `clean` は要らず、`make test install` でよい。

キーを求められない (`perl` が `PATH` にないなど) ときは、作り直しを判断できないので
理由を表示して失敗する。root が作り直すと `build/` の持ち主が変わり、以後は一般ユーザーが
更新できなくなるので、リポジトリの持ち主が root でなければ root での変換は失敗させる。

インストール済みの `LC_CTYPE` は OS を更新しても古いまま残り、文字分類が新しい `C.UTF-8` と
ずれる。`check-installed` で `cmp` して、古ければ失敗させる。

## X11

Xlib は未登録の locale 名を拒否する (`XSupportsLocale()` が偽)。
`/usr/local/lib/X11/locale/locale.alias` に別名を足すと通ることを、一時コピーで確認済み。
言語別の 5 locale それぞれに、コロンなし・ありの 2 行を足す:

    ja_JP.UTF-8@cjkwide     ja_JP.UTF-8
    ja_JP.UTF-8@cjkwide:    ja_JP.UTF-8

libX11 パッケージのファイルなので、更新で追記が消える可能性がある。そのため `install` とは分け、
何度実行しても重複しないようにする。

## 使い方

    LANG=ja_JP.UTF-8
    LC_CTYPE=ja_JP.UTF-8@cjkwide

これを推奨する。`LANG` を元の名前のままにすると、メッセージカタログの検索などに影響しない。
`LANG` や `LC_ALL` に言語別の `@cjkwide` を直接指定することもできる。

## テスト

`PATH_LOCALE` で `BUILDDIR` を読み、小さな C プログラムで次を調べる。言語別 locale の
symlink 先も解決できるよう、テスト用の木には元の locale への symlink も置く。
`BUILDDIR` は `make test` が環境変数 `CJKWIDE_BUILD` でテストに渡す。

1. **全コードポイント:** U+0000..10FFFF で `C.UTF-8` と比較する。規則の対象は幅 1 から 2 に
   変わり、ほかは幅が同じ。`iswctype()` の 12 分類と `towlower()`/`towupper()` は全文字で同じ。
2. **代表文字:** U+00A1, U+03B1, U+2460, U+2500, U+E000 は 2、U+0041 は 1、U+3042 は 2、
   U+0300 は 0。
3. **locale の読み込み:** 言語別の 5 つは `setlocale(LC_ALL, ...)` が成功し、CODESET が `UTF-8`。
   `C.UTF-8@cjkwide` は `setlocale(LC_CTYPE, ...)` が成功する。
4. **異常系:** マジックの破損、途中で切れたファイルなどで変換が失敗し、出力が残らない。
5. **install / deinstall:** 一時 `DESTDIR` で、追加と削除の結果を確認する。X11 の別名は
   コピーした `locale.alias` で、重複しないことと元に戻ることを確認する。
6. **作り直し:** キーが同じなら変換せず、変われば変換し直してキーを更新する。
   `perl` がなければ変換せずに失敗し、root (`UID=0` で模擬) は他人の `build/` を作り直さない。
7. **check-installed:** 未インストールと、古いものがインストールされている場合に失敗する。

## 対象外

- libc の `wcwidth()` を使わず、独自に幅を決めるアプリや端末の設定 (vim の `ambiwidth` など)。
- UTF-8 以外の locale、`@cjknarrow` など他の修飾子。
- ビッグエンディアン機。
- FreeBSD 本体への取り込み、ports 化。
