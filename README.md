# BU40N-AutoSpeed

ロジテックのUSB外付け光学ドライブ LBD-LPWAWU3CNDB（内部機構 HL-DT-ST BD-RE BP71N）について、読み込み速度の実測、SCSI/MMCコマンドの違い、Windows上での自動化を記録する実験用リポジトリです。

## 検証結果（2027-01-01）

| 項目 | 結果 |
|---|---|
| 初期ファームウェア | BP71N 1.03 |
| 検証時ファームウェア | BU40N 1.03（patched） |
| 接続 | USBバスパワー、Windows 11 |
| DVD Shrink・通常状態 | 2.589 MB/s（比較対象範囲） |
| DVD Shrink・高速状態 | 5.213 MB/s（同一範囲） |
| 同一範囲の高速化 | 約2.01倍 |
| MakeMKVの表示最大 | 8.0倍速（10.6 M/s表示） |
| 音楽CD・BD | 未検証 |
| ログオン時自動化 | v0.2.1：再起動後の自動適用を実機確認 |

詳細は [検証記録](docs/measurements.md) を参照してください。速度を変更する要求に SCSI Status: Good が返るだけでは、実際の速度変更を証明できません。

## 対象と注意事項

- 本リポジトリは物理ドライブの読み込み性能に関する記録です。規格外の回転速度を目指すものではありません。
- 確認した機器・ファームウェア以外に結果を一般化しないでください。市販メディアの保護解除や内容の保存は本プロジェクトの対象外です。
- 他機種向けファームウェアを書き込むと故障、保証喪失、復旧不能の可能性があります。ファームウェア本体や書き換えツールは配布しません。
- 激しい振動、異音、USB切断、読取りエラーが発生した場合は運転を止めてください。
- 個体のシリアル番号、USBキャプチャ原本、ディスク内容、ローカルの個人パスは収録していません。

## 構成

- `docs/measurements.md` — 実測と解析の記録
- `docs/automation.md` — 自動化の設計と検証計画
- `scripts/Get-OpticalDriveProfile.ps1` — Windows PowerShell 5.1用の読み取り専用診断スクリプト
- `scripts/Enable-BU40NSpeed.ps1` — DVD-ROM限定の手動速度要求（実験版）
- `scripts/Watch-BU40NSpeed.ps1` — メディア検出・速度要求の監視（最大5回再試行）
- `scripts/Install-AutoSpeed.ps1` — ローカルへの依存ファイル配置・ログオンタスク登録

診断スクリプトは速度変更・ファームウェア書き込み・ディスク内容の読み出しを行いません。v0.2.1は単一Windows実機でログオン後の自動適用を確認済みです。転送速度の再測定、他の環境・メディアは未検証です。インストーラーを実行した場合のみ自動起動を登録・更新します。手順と制限は [自動化設計](docs/automation.md) を確認してください。sg3_utilsとMakeMKVは別途導入が必要です。

## 参考資料

- [sg3_utils](https://doug-gilbert.github.io/sg3_utils.html)
- [USBPcap](https://desowin.org/usbpcap/)
- [Wireshark](https://www.wireshark.org/)
- [MakeMKV公式フォーラム：ドライブ速度制御](https://forum.makemkv.com/forum/viewtopic.php?t=22689)
- [MakeMKV公式フォーラム：LibreDriveの説明](https://forum.makemkv.com/forum/viewtopic.php?t=18856)

本リポジトリは各メーカー・ソフトウェア開発元の公式プロジェクトではありません。
