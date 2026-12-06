import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart' as pc;

/// XBK1-compatible CBC file transform. Only one 64 KiB block is resident.
class BackupFileCrypto {
  static Uint8List _key(String password, List<int> salt) {
    var d = sha256.convert([...salt, ...utf8.encode(password)]).bytes;
    for (var i = 0; i < 10000; i++) {
      d = sha256.convert([...d, ...salt]).bytes;
    }
    return Uint8List.fromList(d);
  }

  static Future<void> transform(String input, String output, String password,
      {required bool encrypt}) async {
    final src = await File(input).open();
    final dest = await File(output).open(mode: FileMode.write);
    try {
      final random = Random.secure();
      late Uint8List salt, iv;
      if (encrypt) {
        salt =
            Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
        iv = Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
        await dest.writeFrom([...utf8.encode('XBK1'), ...salt, ...iv]);
      } else {
        final header = await src.read(36);
        if (header.length != 36 ||
            utf8.decode(header.sublist(0, 4), allowMalformed: true) != 'XBK1')
          throw const FormatException('备份头损坏');
        salt = header.sublist(4, 20);
        iv = header.sublist(20, 36);
      }
      final cipher = pc.CBCBlockCipher(pc.AESEngine())
        ..init(encrypt,
            pc.ParametersWithIV(pc.KeyParameter(_key(password, salt)), iv));
      final length = await src.length();
      final remaining = length - (encrypt ? 0 : 36);
      if (!encrypt && (remaining == 0 || remaining % 16 != 0))
        throw const FormatException('备份长度不完整');
      while (true) {
        final chunk = await src.read(65536);
        final last = await src.position() == length;
        Uint8List block = chunk;
        if (encrypt && last) {
          final padding = 16 - chunk.length % 16;
          block = Uint8List(chunk.length + padding)..setAll(0, chunk);
          block.fillRange(chunk.length, block.length, padding);
        }
        final result = Uint8List(block.length);
        for (var offset = 0; offset < block.length; offset += 16) {
          cipher.processBlock(block, offset, result, offset);
        }
        if (!encrypt && last) {
          final pad = result.last;
          if (pad < 1 ||
              pad > 16 ||
              result.skip(result.length - pad).any((b) => b != pad))
            throw const FormatException('密码错误或备份损坏');
          await dest.writeFrom(result, 0, result.length - pad);
        } else {
          await dest.writeFrom(result);
        }
        if (last) break;
      }
    } finally {
      await src.close();
      await dest.close();
    }
  }
}
