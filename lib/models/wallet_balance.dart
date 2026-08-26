class WalletBalance {
  const WalletBalance({required this.balanceKopecks, required this.currency});

  final int balanceKopecks;
  final String currency;

  Map<String, Object?> toJson() => {
    'balance_kopecks': balanceKopecks,
    'currency': currency,
  };

  factory WalletBalance.fromJson(Map<String, Object?> json) {
    final balance = (json['balance_kopecks'] as num?)?.toInt();
    final currency = json['currency'] as String?;
    if (balance == null ||
        balance < 0 ||
        currency == null ||
        currency.isEmpty) {
      throw const FormatException('Invalid wallet balance');
    }
    return WalletBalance(balanceKopecks: balance, currency: currency);
  }
}

class WalletBalanceCache {
  const WalletBalanceCache({this.serverUrl = '', this.balance, this.updatedAt});

  final String serverUrl;
  final WalletBalance? balance;
  final DateTime? updatedAt;

  bool matchesServer(String value) =>
      serverUrl.isNotEmpty &&
      serverUrl == value.trim().replaceFirst(RegExp(r'/+$'), '');

  Map<String, Object?> toJson() => {
    'server_url': serverUrl,
    'balance': balance?.toJson(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  factory WalletBalanceCache.fromJson(Map<String, Object?> json) {
    final rawBalance = json['balance'];
    return WalletBalanceCache(
      serverUrl: json['server_url'] as String? ?? '',
      balance: rawBalance is Map
          ? WalletBalance.fromJson(Map<String, Object?>.from(rawBalance))
          : null,
      updatedAt: json['updated_at'] is String
          ? DateTime.tryParse(json['updated_at']! as String)
          : null,
    );
  }
}
