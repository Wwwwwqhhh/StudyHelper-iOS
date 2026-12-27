# Offline document dependencies

- JSZip 3.10.1 (`jszip.min.js`, MIT option). Reads PPTX packages without extracting files to disk.
- CFB 1.2.2 (`cfb.min.js`, Apache-2.0). Reads the container streams in legacy PPT files.
- html2canvas 1.4.1 (`html2canvas.min.js`, MIT). Renders the local slide preview into an image for a multimodal knowledge answer.
- Tesseract.js 6.0.1 (`tesseract.esm.min.js` and the worker in `ocr-assets.js`) and tesseract.js-core 6.1.2 (non-SIMD LSTM WASM in `ocr-assets.js`), Apache-2.0.
- `@tesseract.js-data/eng` and `@tesseract.js-data/chi_sim` 1.0.0, `4.0.0_best_int/*.traineddata.gz`, Apache-2.0. The original compressed data is base64-encoded in `ocr-assets.js`.

The worker script and WASM loader are stored as strings so the local WebView can start them from blob URLs. The recognizer uses bundled language data and does not fetch remote resources.

The legacy presentation reader follows Microsoft's [presentation slide records](https://learn.microsoft.com/en-us/openspecs/office_file_formats/ms-ppt/307e6d12-7304-47a8-acbd-3e7b8041ad3c) and [OfficeArt image records](https://learn.microsoft.com/en-us/openspecs/office_file_formats/ms-odraw/c67b883b-8136-4e91-a1a3-2981d16e934f).
