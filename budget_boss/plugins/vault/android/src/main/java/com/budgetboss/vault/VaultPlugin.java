package com.budgetboss.vault;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;

// Registered with both the app and headless SMS engines.
public final class VaultPlugin implements FlutterPlugin {
    private static final String ALIAS = "budget_boss_db_v1";
    private MethodChannel channel;

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        io.flutter.plugin.common.BinaryMessenger messenger = binding.getBinaryMessenger();
        channel = new MethodChannel(messenger, "budget_boss/vault",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue());
        channel.setMethodCallHandler((call, result) -> {
            try {
                Context context = binding.getApplicationContext();
                android.content.SharedPreferences prefs =
                    context.getSharedPreferences("throttle", Context.MODE_PRIVATE);
                switch (call.method) {
                    case "attempts":
                        result.success(prefs.getString("pin", null));
                        break;
                    case "setAttempts":
                        if (!prefs.edit().putString("pin", (String) call.arguments).commit()) {
                            throw new IllegalStateException();
                        }
                        result.success(null);
                        break;
                    case "open":
                        byte[] bytes = load(context, Boolean.TRUE.equals(call.arguments));
                        try {
                            // StandardMethodCodec encodes the reply synchronously.
                            result.success(bytes);
                        } finally {
                            Arrays.fill(bytes, (byte) 0);
                        }
                        break;
                    default:
                        result.notImplemented();
                }
            } catch (Exception error) {
                result.error("LOCKED", "Secure database unavailable", null);
            }
        });
    }

    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
    }

    private static synchronized byte[] load(Context context, boolean provision) throws Exception {
        AtomicFile file = new AtomicFile(new File(context.getNoBackupFilesDir(), "wallet.key"));
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        SecretKey key = (SecretKey) store.getKey(ALIAS, null);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        if (!file.getBaseFile().exists() && provision) {
            if (key == null) {
                KeyGenerator generator = KeyGenerator.getInstance("AES", "AndroidKeyStore");
                generator.init(new KeyGenParameterSpec.Builder(ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setKeySize(256).setBlockModes("GCM").setEncryptionPaddings("NoPadding").build());
                key = generator.generateKey();
            }
            byte[] secret = new byte[32];
            new SecureRandom().nextBytes(secret);
            byte[] iv;
            byte[] encrypted;
            try {
                cipher.init(Cipher.ENCRYPT_MODE, key);
                iv = cipher.getIV();
                encrypted = cipher.doFinal(secret);
            } finally {
                Arrays.fill(secret, (byte) 0);
            }
            FileOutputStream out = file.startWrite();
            try {
                out.write(iv);
                out.write(encrypted);
                out.getFD().sync();
                file.finishWrite(out);
            } catch (Exception e) {
                file.failWrite(out);
                throw e;
            }
        }
        // Always read back and authenticate the persisted envelope before use.
        byte[] data = file.readFully();
        if (key == null || data.length != 60) throw new IllegalStateException();
        cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, data, 0, 12));
        return cipher.doFinal(data, 12, 48);
    }
}
