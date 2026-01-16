# StudyTogether SNS (Ruby)

学習共有のためのミニWebアプリです（WEBrick + ERB、追加インストール不要）。

## 事前準備

- Ruby が入っていることを確認してください。
- Mac: ターミナルで `ruby -v` を実行し、バージョンが表示されればOKです。
- Windows: PowerShell で `ruby -v` を実行し、バージョンが表示されればOKです。

### Ruby が入っていない場合

- macOS:
  - Homebrew がある場合: `brew install ruby`
  - ない場合: https://www.ruby-lang.org/ja/documentation/installation/ を参照
- Windows:
  - RubyInstaller を使用: https://rubyinstaller.org/
  - インストール後に `ruby -v` で確認

## 起動手順

1. このフォルダ（`studytogether`）に移動します。
2. `app.rb` を実行します。

```bash
cd /path/to/studytogether
ruby app.rb
```

3. ブラウザで `http://127.0.0.1:4567` を開きます。

### Windows の起動例 (PowerShell)

```powershell
cd C:\path\to\studytogether
ruby app.rb
```

## 終了方法

ターミナルで `Ctrl + C` を押して停止します。

## データ保存先

投稿・記録は `data/store.json` に保存されます。
