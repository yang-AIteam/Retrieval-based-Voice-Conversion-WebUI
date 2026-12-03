# rvc_hubert_loader.py の概要

本ファイルは、独自に学習した SensorHubert（transformers 形式）を、RVC の既存 HuBERT（fairseq 形式）の代わりにそのまま使えるようにするためのローダーです。RVC 本体のコードは「モデルを読み込む 1 か所」を差し替えるだけで済みます。主に以下の 3 つの部分で構成されています。

## 1. `normalize_source` — 入力波形の正規化

音声波形を発話ごとに「平均 0・分散 1」に揃える関数です。
- fairseq の HuBERT が学習時に行っていた正規化（layer_norm）と同じ処理です。
- パディング部分（無音の埋め草）は統計の計算から除外するため、バッチ内で長さが異なる音声でも正しく正規化されます。
- すでに正規化済みの波形に再度かけても結果はほぼ変わらないため、二重にかかっても問題ありません。

## 2. `class RVCHubert` — RVC 互換のラッパー

transformers の HubertModel を包み、RVC が期待する fairseq 形式の呼び出し方（`extract_features()`）を提供するクラスです。
- RVC 側は従来どおり `extract_features(...)` を呼ぶだけで、SensorHubert の特徴量（第 12 層、768 次元）を受け取れます。
- fairseq と transformers でのパディングマスクの表現の違いを内部で吸収します。
- `normalize_input` が有効な場合、特徴抽出の前に `normalize_source` で入力を正規化します。RVC の推論パイプラインは波形を正規化しないため、正規化前提で学習したモデル（教師が mHuBERT-147 の場合）にスケールのずれた入力が渡るのを防ぎます。

## 3. `load_sensor_hubert` — モデル読み込みの入口

RVC から呼び出す読み込み関数で、使用準備が整った `RVCHubert` を返します。
- `config.json`（hf_model/ 内）からモデル構造を作成し、`sensor_hubert_rvc.pth` の重みを読み込みます。
- 推論モードに設定し、指定デバイス（CPU / CUDA）へ配置します。
- 入力正規化の有無は、`.pth` と同じフォルダにある `sensor_hubert_meta.json` から自動で判定します。このファイルがない古いモデルは「正規化なし」として扱われるため、従来のモデルもそのまま使えます。
