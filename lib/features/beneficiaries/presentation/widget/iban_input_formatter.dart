import 'package:flutter/services.dart';

/// Groups IBAN characters for display without changing their checksum.
class IbanInputFormatter extends TextInputFormatter {
  const IbanInputFormatter();

  static final _spaces = RegExp(r'[\s\u00a0\u202f]');
  static final _allowed = RegExp(r'^[A-Za-z0-9]*$');

  static String format(String input) {
    final compact = input.replaceAll(_spaces, '').toUpperCase();
    return [
      for (var i = 0; i < compact.length; i += 4)
        compact.substring(i, i + 4 > compact.length ? compact.length : i + 4),
    ].join(' ');
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) return newValue;
    var compact = newValue.text.replaceAll(_spaces, '');
    if (!_allowed.hasMatch(compact) || compact.length > 34) return oldValue;

    int countBefore(int offset) {
      if (offset < 0) return compact.length;
      final end = offset.clamp(0, newValue.text.length).toInt();
      return newValue.text.substring(0, end).replaceAll(_spaces, '').length;
    }

    var base = countBefore(newValue.selection.baseOffset);
    var extent = countBefore(newValue.selection.extentOffset);
    // Backspace over an inserted separator deletes the preceding character;
    // forward-delete over it deletes the following character.
    if (oldValue.selection.isCollapsed && newValue.selection.isCollapsed &&
        oldValue.text.length == newValue.text.length + 1 &&
        oldValue.text.replaceAll(_spaces, '') == compact) {
      final backspace = newValue.selection.extentOffset < oldValue.selection.extentOffset;
      final index = backspace ? extent - 1 : extent;
      if (index >= 0 && index < compact.length) {
        compact = compact.substring(0, index) + compact.substring(index + 1);
        base = extent = index;
      }
    }

    final formatted = format(compact);
    int displayOffset(int count) {
      if (count <= 0) return 0;
      final offset = count + (count - 1) ~/ 4;
      return offset.clamp(0, formatted.length).toInt();
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection(
        baseOffset: displayOffset(base),
        extentOffset: displayOffset(extent),
        affinity: newValue.selection.affinity,
        isDirectional: newValue.selection.isDirectional,
      ),
      composing: TextRange.empty,
    );
  }
}
