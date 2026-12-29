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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: InputDecorator(
        decoration: InputDecoration(
          fillColor: Theme.of(context).colorScheme.surfaceContainer,
          prefixIconColor: Theme.of(context).colorScheme.primary,
          labelText: 'Wallet view',
          prefixIcon: const Icon(Icons.account_balance_wallet_outlined),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            key: const Key('wallet-view-selector'),
            isExpanded: true,
            borderRadius: BorderRadius.circular(24),
            icon: const Icon(Icons.expand_more_rounded),
            style: Theme.of(context).textTheme.titleMedium,
            value: provider.selectedWallet?.id ?? 'all',
            items: [
              const DropdownMenuItem(value: 'all', child: Text('All Wallets')),
              for (final key in overview.keys)
                DropdownMenuItem(
                  value: key.id,
                  child: Text(
                    overview.label(key),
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
