// ============================================================
// E2E ШИФРОВАНИЕ — Double Ratchet-подобная реализация
//
// Принцип работы:
// 1. При регистрации генерируется пара ключей (публичный + приватный)
// 2. Приватный ключ хранится ТОЛЬКО на устройстве (в Hive, зашифрован)
// 3. Публичный ключ отправляется на сервер
// 4. При написании сообщения — шифруем публичным ключом ПОЛУЧАТЕЛЯ
// 5. Сервер видит только зашифрованные байты, не может их прочитать
// 6. После прочтения сообщения удаляются с сервера
// ============================================================

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final e2eServiceProvider = Provider<E2EService>((ref) => E2EService());

class E2EService {
  static const _keyBoxName = 'crypto_keys';
  static const _privateKeyField = 'private_key';
  static const _publicKeyField = 'public_key';

  // Используем X25519 для обмена ключами (Diffie-Hellman)
  // и AES-GCM для симметричного шифрования сообщений
  final _x25519 = X25519();
  final _aesgcm = AesGcm.with256bits();

  Box get _keyBox => Hive.box(_keyBoxName);

  // -----------------------------------------------------------
  // Генерация пары ключей при первом запуске
  // -----------------------------------------------------------
  Future<({String publicKeyBase64, String privateKeyBase64})>
      generateKeyPair() async {
    final keyPair = await _x25519.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    final privateKeyBytes = await keyPair.extractPrivateKeyBytes();

    final publicKeyBase64 = base64.encode(publicKey.bytes);
    final privateKeyBase64 = base64.encode(privateKeyBytes);

    // Сохраняем ТОЛЬКО на устройстве
    await _keyBox.put(_publicKeyField, publicKeyBase64);
    await _keyBox.put(_privateKeyField, privateKeyBase64);

    return (
      publicKeyBase64: publicKeyBase64,
      privateKeyBase64: privateKeyBase64,
    );
  }

  // -----------------------------------------------------------
  // Загружаем существующие ключи или генерируем новые
  // -----------------------------------------------------------
  Future<String> getOrCreatePublicKey() async {
    final existing = _keyBox.get(_publicKeyField) as String?;
    if (existing != null) return existing;

    final keys = await generateKeyPair();
    return keys.publicKeyBase64;
  }

  // -----------------------------------------------------------
  // ШИФРОВАНИЕ сообщения перед отправкой
  //
  // Алгоритм:
  // 1. Генерируем временную (ephemeral) пару ключей
  // 2. Вычисляем общий секрет через X25519 DH
  // 3. Шифруем AES-GCM этим секретом
  // 4. Передаём получателю: ephemeral_pubkey + iv + ciphertext
  // -----------------------------------------------------------
  Future<String> encryptMessage({
    required String plaintext,
    required String recipientPublicKeyBase64,
  }) async {
    // Декодируем публичный ключ получателя
    final recipientPubKeyBytes = base64.decode(recipientPublicKeyBase64);
    final recipientPublicKey = SimplePublicKey(
      recipientPubKeyBytes,
      type: KeyPairType.x25519,
    );

    // Временная пара ключей для этого сообщения
    final ephemeralKeyPair = await _x25519.newKeyPair();
    final ephemeralPublicKey = await ephemeralKeyPair.extractPublicKey();

    // Вычисляем общий секрет
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: ephemeralKeyPair,
      remotePublicKey: recipientPublicKey,
    );
    final sharedSecretBytes = await sharedSecret.extractBytes();

    // Шифруем AES-GCM
    final secretKey = await _aesgcm.newSecretKeyFromBytes(
      sharedSecretBytes.sublist(0, 32),
    );
    final nonce = _aesgcm.newNonce();
    final secretBox = await _aesgcm.encrypt(
      utf8.encode(plaintext),
      secretKey: secretKey,
      nonce: nonce,
    );

    // Пакуем всё в одну структуру
    final payload = {
      'epk': base64.encode(ephemeralPublicKey.bytes), // ephemeral public key
      'iv': base64.encode(nonce),
      'ct': base64.encode(secretBox.cipherText),
      'mac': base64.encode(secretBox.mac.bytes),
    };

    return base64.encode(utf8.encode(json.encode(payload)));
  }

  // -----------------------------------------------------------
  // РАСШИФРОВКА полученного сообщения
  // -----------------------------------------------------------
  Future<String> decryptMessage({
    required String encryptedBase64,
  }) async {
    final privateKeyBase64 = _keyBox.get(_privateKeyField) as String?;
    if (privateKeyBase64 == null) {
      throw Exception('Приватный ключ не найден на устройстве');
    }

    // Декодируем payload
    final payloadJson = utf8.decode(base64.decode(encryptedBase64));
    final payload = json.decode(payloadJson) as Map<String, dynamic>;

    final ephemeralPubKeyBytes = base64.decode(payload['epk'] as String);
    final iv = base64.decode(payload['iv'] as String);
    final cipherText = base64.decode(payload['ct'] as String);
    final mac = Mac(base64.decode(payload['mac'] as String));

    // Восстанавливаем приватный ключ
    final privateKeyBytes = base64.decode(privateKeyBase64);
    final myKeyPair = await _x25519.newKeyPairFromSeed(privateKeyBytes);

    // Вычисляем общий секрет
    final ephemeralPublicKey = SimplePublicKey(
      ephemeralPubKeyBytes,
      type: KeyPairType.x25519,
    );
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: myKeyPair,
      remotePublicKey: ephemeralPublicKey,
    );
    final sharedSecretBytes = await sharedSecret.extractBytes();

    // Расшифровываем
    final secretKey = await _aesgcm.newSecretKeyFromBytes(
      sharedSecretBytes.sublist(0, 32),
    );
    final secretBox = SecretBox(cipherText, nonce: iv, mac: mac);
    final plaintext = await _aesgcm.decrypt(secretBox, secretKey: secretKey);

    return utf8.decode(plaintext);
  }

  Future<Map<String, String>> _wrapKeyForPublicKey(
    List<int> messageKeyBytes,
    String targetPublicKeyBase64,
  ) async {
    final targetPubKeyBytes = base64.decode(targetPublicKeyBase64);
    final targetPublicKey = SimplePublicKey(
      targetPubKeyBytes,
      type: KeyPairType.x25519,
    );
    final ephemeralKeyPair = await _x25519.newKeyPair();
    final ephemeralPublicKey = await ephemeralKeyPair.extractPublicKey();

    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: ephemeralKeyPair,
      remotePublicKey: targetPublicKey,
    );
    final sharedSecretBytes = await sharedSecret.extractBytes();
    final wrapKey = await _aesgcm.newSecretKeyFromBytes(
      sharedSecretBytes.sublist(0, 32),
    );
    final keyNonce = _aesgcm.newNonce();
    final wrappedBox = await _aesgcm.encrypt(
      messageKeyBytes,
      secretKey: wrapKey,
      nonce: keyNonce,
    );

    return {
      'epk': base64.encode(ephemeralPublicKey.bytes),
      'kiv': base64.encode(keyNonce),
      'k': base64.encode(wrappedBox.cipherText),
      'kmac': base64.encode(wrappedBox.mac.bytes),
    };
  }

  Future<List<int>> _unwrapKey(Map<String, dynamic> branch, SimpleKeyPair myKeyPair) async {
    final epkBytes = base64.decode(branch['epk'] as String);
    final kiv = base64.decode(branch['kiv'] as String);
    final kCipher = base64.decode(branch['k'] as String);
    final kmac = Mac(base64.decode(branch['kmac'] as String));

    final ephemeralPublicKey = SimplePublicKey(epkBytes, type: KeyPairType.x25519);
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: myKeyPair,
      remotePublicKey: ephemeralPublicKey,
    );
    final sharedSecretBytes = await sharedSecret.extractBytes();
    final wrapKey = await _aesgcm.newSecretKeyFromBytes(
      sharedSecretBytes.sublist(0, 32),
    );
    return _aesgcm.decrypt(SecretBox(kCipher, nonce: kiv, mac: kmac), secretKey: wrapKey);
  }

  // -----------------------------------------------------------
  // ДВОЙНОЙ E2E-КОНВЕРТ (для получателя и отправителя при sync)
  // -----------------------------------------------------------
  Future<String> encryptDualEnvelope({
    required String plaintext,
    required String recipientPublicKeyBase64,
    String? senderPublicKeyBase64,
  }) async {
    final msgKey = await _aesgcm.newSecretKey();
    final msgKeyBytes = await msgKey.extractBytes();
    final msgNonce = _aesgcm.newNonce();
    final msgBox = await _aesgcm.encrypt(
      utf8.encode(plaintext),
      secretKey: msgKey,
      nonce: msgNonce,
    );

    final envelope = <String, dynamic>{
      'v': 2,
      'iv': base64.encode(msgNonce),
      'ct': base64.encode(msgBox.cipherText),
      'mac': base64.encode(msgBox.mac.bytes),
      'r': await _wrapKeyForPublicKey(msgKeyBytes, recipientPublicKeyBase64),
    };

    if (senderPublicKeyBase64 != null && senderPublicKeyBase64.isNotEmpty) {
      envelope['s'] = await _wrapKeyForPublicKey(msgKeyBytes, senderPublicKeyBase64);
    }

    return base64.encode(utf8.encode(json.encode(envelope)));
  }

  // -----------------------------------------------------------
  // БЕЗОПАСНАЯ РАСШИФРОВКА (поддерживает v2, v1 и fallback для открытого текста)
  // -----------------------------------------------------------
  Future<String> tryDecryptMessage({
    required String payload,
    required bool isFromMe,
  }) async {
    try {
      final rawJson = utf8.decode(base64.decode(payload));
      final decoded = json.decode(rawJson);
      if (decoded is! Map<String, dynamic>) return payload;

      // Формат v1 (только для получателя)
      if (decoded.containsKey('epk') && decoded.containsKey('ct')) {
        if (isFromMe) return '[Зашифровано на другом устройстве]';
        return await decryptMessage(encryptedBase64: payload);
      }

      // Формат v2 (двойной конверт)
      if (decoded['v'] == 2 && decoded.containsKey('ct')) {
        final privateKeyBase64 = _keyBox.get(_privateKeyField) as String?;
        if (privateKeyBase64 == null) return '[Нет ключа на устройстве]';

        final branchKey = isFromMe ? 's' : 'r';
        final branchRaw = decoded[branchKey];
        if (branchRaw is! Map) {
          return isFromMe ? '[Исходящее E2E сообщение]' : '[Невозможно расшифровать]';
        }
        final myKeyPair = await _x25519.newKeyPairFromSeed(base64.decode(privateKeyBase64));
        final msgKeyBytes = await _unwrapKey(Map<String, dynamic>.from(branchRaw), myKeyPair);
        final msgKey = await _aesgcm.newSecretKeyFromBytes(msgKeyBytes);

        final iv = base64.decode(decoded['iv'] as String);
        final ct = base64.decode(decoded['ct'] as String);
        final mac = Mac(base64.decode(decoded['mac'] as String));
        final plaintext = await _aesgcm.decrypt(
          SecretBox(ct, nonce: iv, mac: mac),
          secretKey: msgKey,
        );
        return utf8.decode(plaintext);
      }
      return payload;
    } catch (_) {
      return payload;
    }
  }

  // -----------------------------------------------------------
  // Вычисление Safety Number (Код безопасности)
  // Детерминированный 30-значный отпечаток (как в Signal)
  // Включает ID и публичные ключи собеседников.
  // -----------------------------------------------------------
  Future<String> computeSafetyNumber(
    String myId,
    String peerId, {
    String? myPublicKey,
    String? peerPublicKey,
  }) async {
    final pairs = [
      '$myId:${myPublicKey ?? ''}',
      '$peerId:${peerPublicKey ?? ''}',
    ]..sort();
    final combined = 'musicmatch:e2e:v2:${pairs[0]}:${pairs[1]}';
    final hash = await Sha256().hash(utf8.encode(combined));
    final bytes = hash.bytes;

    final chunks = <String>[];
    for (int i = 0; i < 6; i++) {
      final offset = i * 4;
      final val = (bytes[offset] << 24) |
          (bytes[offset + 1] << 16) |
          (bytes[offset + 2] << 8) |
          bytes[offset + 3];
      final positiveVal = val & 0x7FFFFFFF;
      final numStr = (positiveVal % 100000).toString().padLeft(5, '0');
      chunks.add(numStr);
    }
    return chunks.join(' ');
  }

  // -----------------------------------------------------------
  // E2E шифрование и расшифровка бинарных файлов (фото / документы)
  // Формат: [12 байт nonce] + [ciphertext] + [16 байт MAC]
  // -----------------------------------------------------------
  Future<({Uint8List encryptedBytes, String keyBase64})> encryptFileBytes(
    Uint8List plainBytes,
  ) async {
    final secretKey = await _aesgcm.newSecretKey();
    final keyBytes = await secretKey.extractBytes();
    final nonce = _aesgcm.newNonce();
    final box = await _aesgcm.encrypt(
      plainBytes,
      secretKey: secretKey,
      nonce: nonce,
    );

    final out = Uint8List(
      nonce.length + box.cipherText.length + box.mac.bytes.length,
    );
    out.setRange(0, nonce.length, nonce);
    out.setRange(
      nonce.length,
      nonce.length + box.cipherText.length,
      box.cipherText,
    );
    out.setRange(
      nonce.length + box.cipherText.length,
      out.length,
      box.mac.bytes,
    );

    return (encryptedBytes: out, keyBase64: base64.encode(keyBytes));
  }

  Future<Uint8List> decryptFileBytes(
    Uint8List encryptedBytes, {
    required String keyBase64,
  }) async {
    if (encryptedBytes.length < 28) {
      throw Exception('Повреждённый зашифрованный файл');
    }
    final nonce = encryptedBytes.sublist(0, 12);
    final mac = Mac(encryptedBytes.sublist(encryptedBytes.length - 16));
    final cipherText = encryptedBytes.sublist(12, encryptedBytes.length - 16);
    final secretKey = await _aesgcm.newSecretKeyFromBytes(
      base64.decode(keyBase64),
    );
    final plain = await _aesgcm.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: secretKey,
    );
    return Uint8List.fromList(plain);
  }

  // -----------------------------------------------------------
  // Генерация случайного session ID для нового чата
  // -----------------------------------------------------------
  String generateSessionId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
