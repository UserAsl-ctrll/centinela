import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/depot.dart';
import 'imint/network_kind.dart';

/// La cola de descargas de la app, con lo que pone Android.
Depot buildDepot() => Depot(
  queueFile: () async => File('${(await getApplicationSupportDirectory()).path}/descargas.json'),
  platform: DepotPlatform(
    net: _net,
    netChanges: () => Connectivity().onConnectivityChanged,
    freeBytes: () async => _quiet(() => _channel.invokeMethod<int>('free')),
    sha256: Platform.isAndroid ? (f) async => (await _channel.invokeMethod<String>('sha256', {'path': f.path}))! : null,
    onWork: (line, percent) => unawaited(
      _quiet(() => line == null ? _channel.invokeMethod<void>('rest') : _channel.invokeMethod<void>('work', {'line': line, 'percent': percent})),
    ),
    onDone: (j) {
      // Lo pequeño no merece un aviso.
      if ((j.size ?? 0) > 100 << 20) unawaited(_quiet(() => _channel.invokeMethod<void>('done', {'title': j.title})));
    },
  ),
);

const _channel = MethodChannel('centinela/descargas');

Future<T?> _quiet<T>(Future<T?> Function() f) async {
  try {
    return await f();
  } on Object {
    return null;
  }
}

Future<NetNow> _net() async {
  try {
    final r = await Connectivity().checkConnectivity();
    return (online: !(r.isEmpty || r.every((c) => c == ConnectivityResult.none)), free: NetworkKind.isUnmetered(r));
  } on Object {
    return (online: true, free: true); // no se sabe: que lo intente
  }
}
