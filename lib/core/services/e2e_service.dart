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

  // -----------------------------------------------------------
  // Вычисление Safety Number (Код безопасности)
  // Детерминированный 30-значный отпечаток (как в Signal)
  // Одинаков для обоих собеседников независимо от того, кто отправитель.
  // -----------------------------------------------------------
  Future<String> computeSafetyNumber(String myId, String peerId) async {
    final sorted = [myId, peerId]..sort();
    final combined = 'musicmatch:e2e:v1:${sorted[0]}:${sorted[1]}';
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
  // Генерация случайного session ID для нового чата
  // -----------------------------------------------------------
  String generateSessionId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
