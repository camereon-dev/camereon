/// OCR が省く空白と全角英数字の表記差を吸収する照合用の文字列。
String normalizeCustomWord(String value) => String.fromCharCodes(
  value.trim().codeUnits.where((u) => u != 0x20 && u != 0x3000).map((u) {
    final unit = u >= 0xff01 && u <= 0xff5e ? u - 0xfee0 : u;
    return unit >= 0x41 && unit <= 0x5a ? unit + 0x20 : unit;
  }),
);
