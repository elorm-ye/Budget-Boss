import 'package:flutter/material.dart';
import '../../models/wallet.dart';
import '../../providers/app_provider.dart';

/// One shared view filter across Home, Activity and Analytics. This never
/// changes the independent SMS source setting.
class WalletSelector extends StatelessWidget {
  final AppProvider provider;
  const WalletSelector({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    final overview = provider.walletOverview;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Wallet view',
          prefixIcon: Icon(Icons.account_balance_wallet_outlined),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            key: const Key('wallet-view-selector'),
            isExpanded: true,
            value: provider.selectedWallet?.id ?? 'all',
            items: [
              const DropdownMenuItem(value: 'all', child: Text('All Wallets')),
              for (final key in overview.keys)
                DropdownMenuItem(
                  value: key.id,
                  child: Text(
                    key.label(overview.sims),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) =>
                provider.selectWallet(WalletKey.fromId(value)),
          ),
        ),
      ),
    );
  }
}
