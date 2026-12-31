# 自動化の使い方

DVDについては、v0.4.1と同様にsg3_utilsのsg_raw.exeを使って直接速度設定を試みます。再起動直後などにドライブ固有要求が特定のエラー（Illegal Request / Invalid field in CDB）で拒否された場合は、MakeMKVのドライブ一覧取得だけを実行し、再度速度設定を試みます。タイトル解析は行いません。

## 手動で動作確認する

対象のDVD-ROMを挿入し、光学ドライブを使用しているアプリを終了します。PowerShellでリポジトリのルートを開き、実際のsg_raw.exeのパスを指定します。

```powershell
$sg = 'C:\Tools\sg3_utils\sg_raw.exe'
.\scripts\Get-OpticalDriveProfile.ps1 -SgRawPath $sg -Drive D:
.\scripts\Enable-BU40NSpeed.ps1 -SgRawPath $sg -Drive D: -WhatIf
.\scripts\Enable-BU40NSpeed.ps1 -SgRawPath $sg -Drive D:
```

まず機種とファームウェアのリビジョン、メディアのプロファイルを確認します。この手動DVD用スクリプトはDVD-ROM以外には速度設定を行いません。ドライブ固有要求が予期しない応答を返した場合も、その後の速度設定を中止します。

要求が正常完了しても、実際の転送速度が上がったことまではスクリプトだけで判断できません。

## 音楽CD（v0.5.0）

CD-ROMプロファイル（0x0008）を検出した場合は、TOCを取得して全トラックがCD-DAであり、検証済み準備読み込み範囲が存在することを確認します。対象外のディスクはスキップします。対象のCDにはWindows SCSI直接転送で16セクターのREAD CDを192回実行します。音声データはメモリ内で破棄し、保存・ログ出力しません。MakeMKVは使用しません。

```powershell
.\scripts\Enable-BU40NAudioSpeed.ps1 -SgRawPath $sg -Drive D:
```

準備読み込み中は別アプリによる取り込みを開始しないでください。監視ログの `Audio CD warmup completed` は準備読み込みの完了を示し、アプリでの速度上昇自体を保証するものではありません。

## 自動起動を設定する

```powershell
.\scripts\Install-AutoSpeed.ps1 -SgRawPath $sg
```

この処理は、sg3_utilsとスクリプトを `%LOCALAPPDATA%\BU40N-Speed` にコピーします。既存のスクリプトはバックアップしてから更新し、現在のユーザーがログオンしたときにタスクスケジューラから監視処理が起動するようにします。

sg3_utilsをインストール済みの場合は、引数を指定しなくても構いません。初期化時のフォールバックに備え、MakeMKVを通常のインストール先に配置してください。ウィンドウを表示せずに実行しますが、タスクとログは通常どおり確認できます。

## 監視処理の動き

監視処理は3秒ごとに対象ドライブを調べます。ログオン時にすでにDVD-ROMが挿入されている場合も処理対象になります。音楽CDも対応する処理の対象です。ドライブレターは毎回取得するため、接続順で変わるCDROM番号には依存しません。

速度設定に失敗した場合は、3秒、5秒、15秒、30秒と間隔を空け、最大5回まで試します。成功したディスクに速度設定を繰り返し送ることはありません。未対応のメディア、予期しないドライブ応答、試行回数の上限に達した場合は処理を止めます。

アプリ名による一律の実行制限はありません。ただし、ドライブが実際に使用中であれば競合する可能性は残ります。

## ログを確認する

```powershell
Get-Content "$env:LOCALAPPDATA\BU40N-Speed\speed.log" -Tail 20
Get-ScheduledTask -TaskName BU40N-AutoSpeed
```

v0.5.0では起動時に `Watcher started (v0.5.0).` を記録します。DVD処理の正常完了時は `High-speed commands completed` と所要時間・処理方式（directまたはdrive-list fallback）、音楽CDの正常完了時は `Audio CD warmup completed` と所要時間・準備読み込み平均速度を記録します。失敗時には可能な範囲で失敗した処理段階も記録します。

## 停止・無効化

一時停止する場合：

```powershell
Stop-ScheduledTask -TaskName BU40N-AutoSpeed
```

次回ログオンからも停止する場合：

```powershell
Disable-ScheduledTask -TaskName BU40N-AutoSpeed
```

再開する場合：

```powershell
Enable-ScheduledTask -TaskName BU40N-AutoSpeed
Start-ScheduledTask -TaskName BU40N-AutoSpeed
```

## 動作確認と今後の課題

v0.2.1では再起動後の自動適用を確認しています。ただし、タイトル解析を含む処理には22～51秒を要し、その最中に別アプリで読み込みを始めると競合した可能性がありました。

v0.3.0では初期化を省略し、USB再接続後に手動で成功した直接SCSIの手順を採用しました。タスク更新直後の自動適用では2.481秒で速度要求が正常完了しました。しかしPC再起動後の未初期化状態では5回とも失敗しました。GET CONFIGURATIONは正常応答した一方、ドライブ固有要求がIllegal Request / Invalid field in CDB (05/24/00)となりました。このためv0.4.1では、タイトル解析を行わずドライブ一覧だけを取得するCLI操作をフォールバックとして追加しました。手動検証では一覧取得が4.546秒で終了し、ドライブ固有要求が受理され、高速動作を確認しました。v0.4.1では更新直後、PC再起動後、DVD交換後、USB再接続後の4条件すべてで初回の速度設定要求が正常完了しました。所要時間はそれぞれ2.528秒、7.617秒、0.188秒、4.388秒でした。PC再起動後はDVD Shrinkで高速動作も確認しています。DVD交換・USB再接続後の実効転送速度は未測定です。音楽CDの手動準備読み込み後にはMusicBeeで10倍速を確認し、v0.5.0で自動化を追加しました。v0.5.0では更新直後、CD挿入済みでのPC再起動、別のCDへの交換、USB再接続、CDからDVDへの交換の全5条件で初回試行が正常完了し、使用者が高速動作を確認しました。更新直後と再起動後はMusicBeeで10倍速に達しました。検証済みの構成ではv0.5.0を安定版とします。詳細は[検証記録](measurements.md)を参照してください。BDなど他のメディアは未対応です。短時間の抜き差しやスリープ復帰、同一ボリューム情報のディスク交換を見落とす可能性も残ります。
