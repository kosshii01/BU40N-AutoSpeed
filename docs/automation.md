# 自動化設計（実験版）

Windows PowerShell 5.1を対象とする。手動のコマンド順は実機で速度上昇を観察したが、v0.2.1は単一Windows実機でログオン後の自動適用に成功。

## 手動での確認

光学ドライブを使うアプリを閉じ、対象DVD-ROMを挿入する。sg3_utilsの実際の配置先を指定する。次のコマンドはリポジトリのルートから実行。

```powershell
$sg = 'C:\Tools\sg3_utils\sg_raw.exe'
.\scripts\Get-OpticalDriveProfile.ps1 -SgRawPath $sg -Drive D:
.\scripts\Enable-BU40NSpeed.ps1 -SgRawPath $sg -Drive D: -WhatIf
.\scripts\Enable-BU40NSpeed.ps1 -SgRawPath $sg -Drive D:
```

実行対象はBU40N 1.03かつDVD-ROM（profile 0x0010）に限定。パッチ版ファームウェアの使用を想定しているが、バージョン文字列だけではパッチ済みであることを証明できない。元の機材以外では実行しないこと。内部仕様が不明なvendor-specific要求が含まれる。何らかのエラーがあれば追加速度要求を送らず中止する。

## 監視プロセス（試作）

```powershell
.\scripts\Watch-BU40NSpeed.ps1 -SgRawPath $sg
```

- 3秒ごとに対象ドライブを検出。
- 1台だけ認識され、メディアが挿入され、ボリューム識別情報を取得できる場合のみ処理。
- CD-ROM/CD-DA/BD等のプロファイルは処理対象外。
- アプリ名による一律の保留を廃止。実際に装置が使用中で要求が失敗する場合は再試行する。読み込み中に競合する可能性は残る。
- 同一ディスクで最大5回試行。失敗後15、30、60、120秒の待機。成功・非対象メディア・予期しないvendor応答・上限到達で停止。
- ドライブレターを毎回取得し、CDROM1などの番号変更に依存しない。
- ログは `%LOCALAPPDATA%\BU40N-Speed\speed.log`。
- Ctrl+Cで停止。自動起動は明示的に設定しない限り有効にならない。
- ディスクの抜き差しが監視間隔より短く、同一ボリュームに戻った場合には検出できないことがある。スリープ復帰やUSB再接続の挙動は未検証。

### ログオン自動起動について

手動確認後に次を実行する。依存ファイルのコピーと起動確認を先に行い、既存のスクリプトはバックアップする。ログオンタスクは現在のユーザー・通常権限で登録し、ウィンドウを非表示にする。タスク名は BU40N-AutoSpeed。

```powershell
.\scripts\Install-AutoSpeed.ps1
```

既存の %LOCALAPPDATA%\BU40N-Speed\sg3_utils\sg_raw.exe がなければ Downloads 内の候補を検索する。見つからない場合、[公式配布ページ](https://doug-gilbert.github.io/sg3_utils.html) の Windows 1.48 mingw64 ZIP を展開し、 -SgRawPath で実行ファイルを指定する。インストール確認後は Downloads の展開元とZIPを削除できる。MakeMKVは別途 Program Files (x86) にインストールしておく。

```powershell
Get-Content "$env:LOCALAPPDATA\BU40N-Speed\speed.log" -Tail 20
Stop-ScheduledTask -TaskName BU40N-AutoSpeed
Disable-ScheduledTask -TaskName BU40N-AutoSpeed
```

停止・無効化は必要な場合だけ実行する。旧版はDownloadsから実行ファイルを削除したためログオン後に失敗したことを確認。v0.2では依存関係と再試行を修正したが、Windows PowerShell 5.1の起動時のパス初期化に失敗した。v0.2.1でパラメーター既定値のパス解決をスクリプト本体へ移し、ログオン後の自動適用に成功。

## 次の検証

1. 再起動・USB抜き差し後の初期状態。
2. DVD-ROMでの自動起動前後の同一LBA比較。
3. イジェクト、再挿入、別のDVD-ROMへの交換。
4. スリープと復帰。
5. 将来的にCD-DAとBDを独立に測定。DVD向けのvendor-specific要求を他メディアへそのまま流用しない。
6. CDはMusicBeeの取り込みモード、読み取りエラー、AccurateRip等も確認し、速度だけでは判断しない。

## 既知の制限

- MakeMKV/USB装置の応答に依存する。速度設定の成功と転送速度の実測は別。
- 監視間隔の間に他アプリがドライブを開く競合は完全には防げない。
- v0.2.1のログオン後の自動適用を確認済み。ただし初期化開始直後に他のアプリで読み込みを始めると競合する可能性がある。再起動時は初期化完了ログを確認してから使用する。

## v0.2.1 実機確認（2027-01-01）

- 手動でタスクを起動してから速度要求の正常完了まで22秒。
- PC再起動後、ログオン時に監視が起動し、挿入済みDVD-ROMを即時検出。51秒後に速度要求がすべて正常完了。
- 初期化中にDVD Shrinkで読み込みを始めた際、繰り返し駆動音が発生したと使用者が報告。中止して再開すると高速動作した。競合は推測であり、原因の厳密な特定は未実施。
- 速度要求成功後の転送速度は再測定していない。CD/BDは対象外。
