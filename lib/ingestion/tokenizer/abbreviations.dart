/// Abbreviations whose trailing period does NOT end a sentence. Stored
/// lowercase without the final dot; internal dots kept ("e.g" matches
/// "e.g."). Checked against the token preceding a period candidate.
const Set<String> kAbbreviations = {
  // Honorifics
  'mr', 'mrs', 'ms', 'dr', 'prof', 'rev', 'fr', 'sr', 'jr', 'st', 'hon',
  'capt', 'col', 'gen', 'lt', 'sgt', 'cmdr', 'gov', 'sen', 'rep', 'pres',
  // Latin & scholarly
  'etc', 'eg', 'e.g', 'ie', 'i.e', 'cf', 'al', 'et.al', 'viz', 'vs', 'v',
  'ca', 'c', 'ibid', 'op', 'loc', 'id',
  // Structure & references
  'fig', 'figs', 'eq', 'eqs', 'ch', 'chap', 'sec', 'no', 'nos', 'vol',
  'vols', 'pp', 'p', 'pt', 'ed', 'eds', 'trans', 'app', 'para',
  // Measures & quantities
  'approx', 'est', 'min', 'max', 'avg', 'dept', 'div', 'inc', 'ltd', 'co',
  'corp', 'mt', 'ft', 'in', 'oz', 'lb', 'lbs', 'hr', 'hrs', 'kg',
  'km', 'cm', 'mm',
  // Places & institutions
  'u.s', 'u.k', 'u.n', 'e.u', 'd.c', 'u.s.a', 'u.s.s.r',
  // Degrees & time
  'ph.d', 'm.d', 'b.a', 'm.a', 'b.sc', 'm.sc', 'll.b',
  'a.m', 'p.m', 'a.d', 'b.c', 'b.c.e', 'c.e',
  // Months (citation style)
  'jan', 'feb', 'mar', 'apr', 'jun', 'jul', 'aug', 'sep', 'sept', 'oct',
  'nov', 'dec',
};

/// True when [word] (a token whose text ends with a period, passed
/// WITHOUT that final period, e.g. "Mr", "e.g", "J") should be treated
/// as an abbreviation rather than a sentence end.
bool isAbbreviation(String word) {
  final stripped = word.replaceAll(RegExp(r'''^["'“”‘’(\[]+'''), '');
  if (stripped.isEmpty) return false;
  // Single-letter initial: "J." in "J. K. Rowling".
  if (stripped.length == 1 &&
      stripped.toUpperCase() == stripped &&
      RegExp(r'[A-Z]').hasMatch(stripped)) {
    return true;
  }
  return kAbbreviations.contains(stripped.toLowerCase());
}
