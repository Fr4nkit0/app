/// The wa.me link that opens a WhatsApp chat with [phone], or null when it
/// has no digits.
///
/// wa.me needs the international number. Stored phones are local Salta
/// numbers (`387 587-4823`), so a ten-digit local number gets the Argentine
/// mobile prefix `549`; a leading trunk `0` is dropped, and a number that
/// already carries `54` (with or without the mobile `9`) keeps it once.
Uri? whatsAppUri(String? phone) {
  if (phone == null) return null;
  var digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;
  if (digits.startsWith('54') && digits.length > 10)
    digits = digits.substring(2);
  if (digits.startsWith('9') && digits.length > 10)
    digits = digits.substring(1);
  if (digits.startsWith('0')) digits = digits.substring(1);
  return Uri.parse('https://wa.me/549$digits');
}
