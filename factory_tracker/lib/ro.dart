/// Romanian count phrases: "1 articol", "3 articole", "20 de articole".
/// (From 20 up, numbers whose last two digits are 00 or 20-99 take "de".)
String roCount(int n, String one, String many) {
  if (n == 1) return '1 $one';
  final lastTwo = n % 100;
  final needsDe = n >= 20 && (lastTwo == 0 || lastTwo >= 20);
  return needsDe ? '$n de $many' : '$n $many';
}
