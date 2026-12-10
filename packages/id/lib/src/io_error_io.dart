import 'dart:io';

/// A socket, TLS or HTTP failure below the SDKs (`SocketException`,
/// `HandshakeException`, `HttpException`, …): the connection failed after
/// the request had started, mid-body or during the handshake.
bool isIoError(Object error) => error is IOException;
