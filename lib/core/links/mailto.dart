/// Baut einen `mailto:`-Verweis, den Mail-Apps richtig lesen.
///
/// `Uri(queryParameters: …)` kodiert nach den Regeln für Web-Formulare
/// (`application/x-www-form-urlencoded`): Ein Leerzeichen wird dort zu `+`.
/// Für `mailto:` gilt aber RFC 6068, und danach ist `+` ein ganz normales
/// Pluszeichen. Gmail, Outlook und die iOS-Mail-App zeigen dann wörtlich
/// „Hallo+Frau+Müller" an. Hier wird deshalb jedes Zeichen außerhalb der
/// sicheren Menge prozentkodiert – ein Leerzeichen als `%20`, ein
/// Zeilenumbruch als `%0A`.
Uri mailtoUri({required String to, String? subject, String? body}) {
  final query = <String>[
    if (subject != null && subject.isNotEmpty)
      'subject=${Uri.encodeComponent(subject)}',
    if (body != null && body.isNotEmpty)
      // Zeilenumbrüche nach RFC 6068 als CRLF. Einige Mail-Apps auf Android
      // verschlucken ein einzelnes LF sonst.
      'body=${Uri.encodeComponent(body.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n'))}',
  ];

  // Die Adresse selbst ebenfalls kodieren, aber das `@` lesbar lassen – es
  // ist in einem mailto-Pfad erlaubt, und manche Apps erkennen sonst den
  // Empfänger nicht.
  final address = Uri.encodeComponent(to.trim()).replaceAll('%40', '@');

  return Uri.parse(
    query.isEmpty ? 'mailto:$address' : 'mailto:$address?${query.join('&')}',
  );
}
