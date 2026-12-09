# freebsd-locale-cjkwide

`①`、`α`、`■` のような曖昧幅の文字 (Unicode の East Asian Width が Ambiguous) を、
2 桁幅として扱う FreeBSD 用の UTF-8 locale です。名前は Cygwin の `@cjkwide` に合わせています。

次の locale を追加します。既存の locale は変更しません。

- `ja_JP.UTF-8@cjkwide`
- `ko_KR.UTF-8@cjkwide`
- `zh_CN.UTF-8@cjkwide`
- `zh_TW.UTF-8@cjkwide`
- `zh_HK.UTF-8@cjkwide`
- `C.UTF-8@cjkwide` (上の 5 つが共有する実体。`LC_CTYPE` 専用)

## 必要なもの

- FreeBSD (リトルエンディアン機)。15.1-RELEASE (amd64) で確認
- Perl 5。5.42 で確認

FreeBSD のソース (`/usr/src`) は不要です。`make test` には `cc` も使います。

## インストール

```sh
make
make test               # 任意。root 権限は不要
sudo make install       # /usr/share/locale に追加
```

X11 アプリを使う場合は、Xlib に locale 名を登録します。

```sh
sudo make install-x11
```

## 設定

sh 系のシェルの場合:

```sh
export LANG=ja_JP.UTF-8
export LC_CTYPE=ja_JP.UTF-8@cjkwide
```

文字幅に関係するのは `LC_CTYPE` だけです。`LANG` を元の名前のままにしておくと、
メッセージカタログの検索などに影響しません。

端末側でも、曖昧幅の文字を 2 桁で表示するように設定してください
(xterm なら `xterm -cjk_width`)。

## 確認

8 桁で折り返すと、違いが分かります。

```sh
for l in ja_JP.UTF-8 ja_JP.UTF-8@cjkwide; do
  echo "== $l"
  echo '①②③④αβγδ■□●○' | LC_ALL=$l fold -w 8
done
```

```
== ja_JP.UTF-8
①②③④αβγδ
■□●○
== ja_JP.UTF-8@cjkwide
①②③④
αβγδ
■□●○
```

## 更新

| 更新したもの | 実行するコマンド |
|---|---|
| FreeBSD、Perl | `make test` の後に `sudo make install` |
| libX11 | `sudo make install-x11` |

インストールした `LC_CTYPE` は、FreeBSD を更新しても古いまま残ります。
文字分類や大文字・小文字の変換が新しい `C.UTF-8` とずれるので、作り直してください。
`make` は、`C.UTF-8` の内容か Perl の Unicode のバージョンが変わったときだけ変換し直します。

インストール済みのものが古くなっていないかは、次で確かめられます。

```sh
make check-installed
```

古ければ、理由を表示して失敗します。root 権限は不要です。
`freebsd-update install` の後に実行するか、定期的に実行するとよいでしょう。
たとえば自分の crontab に次の行を足すと、古いときだけメールが届きます
(パスはこのリポジトリの場所に合わせてください)。
cron の既定の `PATH` には `/usr/local/bin` がなく `perl` が見つからないので、
`PATH` の行も必要です。

```
PATH=/usr/bin:/bin:/usr/local/bin
0 9 * * * make -s -C /path/to/freebsd-locale-cjkwide check-installed
```

`check-installed` は確認のために `build/` を作り直すことがあるので、
root ではなく、リポジトリの持ち主として実行してください。
同じ理由で、OS などの更新後は `sudo make install` の前に一般ユーザーで `make test` を実行してください。
root が作り直そうとすると、`build/` の持ち主が変わらないよう、エラーで止まります。

libX11 の更新では、登録した locale 名が消えることがあります。

## アンインストール

```sh
sudo make deinstall-x11     # install-x11 を実行した場合
sudo make deinstall
```

先にシェルの設定から `@cjkwide` を外してください。

## 仕組み

インストール済みの `/usr/share/locale/C.UTF-8/LC_CTYPE` を Perl スクリプト `mkcjkwide.pl` で読み、
**幅が 1 で、かつ East Asian Width が Ambiguous の文字を幅 2 に**書き換えます。
文字分類や大文字・小文字の変換は変わりません。

- 私用領域 (PUA) も 2 になります。Nerd Fonts や Powerline のアイコンも 2 桁扱いです。
- 結合文字は 0 のままです。
- U+00AD (SOFT HYPHEN) は Ambiguous ですが、`C.UTF-8` で表示できない文字 (幅 -1)
  なので変わりません。vim の `ambiwidth=double` などでは 2 になるため、結果が異なります。
- どの文字が Ambiguous かは、実行した Perl の Unicode データに従います。

LC_CTYPE の形式は libc の内部仕様なので、想定と違うファイルは変換せずにエラーにします。

詳しくは[設計文書](docs/design.md)を参照してください。

## 困ったとき

**文字や枠の位置がずれる**

端末の曖昧幅の設定を確認してください。次の `x` が縦に揃えば、locale と端末の幅が合っています。

```sh
printf '①②③④ x\nabcd x\n' | LC_ALL=ja_JP.UTF-8@cjkwide column -t
```

**bsddialog などの枠が崩れる**

`@cjkwide` では、ncurses が罫線を UTF-8 の文字ではなく VT100 の罫線モードで描きます。
端末や GNU screen がこれをうまく扱えないと、枠が崩れます。

- GNU screen の中で崩れるなら、外でも崩れるか確認する
- bsddialog なら `--ascii-lines` を付ける

**一部のアプリだけ幅が変わらない**

libc の `wcwidth()` を使わず、独自に文字幅を決めるアプリには効きません。
アプリ側で設定してください (vim なら `set ambiwidth=double`)。

## 関連

- [locale-eaw](https://github.com/hamano/locale-eaw): Linux 向けの、East Asian Width を調整した locale。このプロジェクトとは別の実装です。

## ライセンス

[BSD-2-Clause](LICENSE)
