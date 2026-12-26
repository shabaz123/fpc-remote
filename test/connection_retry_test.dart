import 'package:flutter_test/flutter_test.dart';
import 'package:fpc_remote/protocol/connection_retry.dart';

void main() {
  test('initial attempt plus five retries regardless of automatic reconnection', () {
    for (final auto in [false, true]) {
      for (var failures = 1; failures <= 5; failures++) {
        expect(shouldRetryConnection(wanted: true, hasConnected: false,
          autoReconnect: auto, failures: failures), isTrue);
      }
      expect(shouldRetryConnection(wanted: true, hasConnected: false,
        autoReconnect: auto, failures: 6), isFalse);
    }
  });
  test('established sessions retry only with automatic reconnection enabled', () {
    expect(shouldRetryConnection(wanted: true, hasConnected: true,
      autoReconnect: true, failures: 10), isTrue);
    expect(shouldRetryConnection(wanted: true, hasConnected: true,
      autoReconnect: false, failures: 1), isFalse);
    expect(shouldRetryConnection(wanted: false, hasConnected: true,
      autoReconnect: true, failures: 1), isFalse);
  });
  test('DHCP acquisition gets a longer and bounded retry interval', () {
    expect(connectionRetryDelay(1, waitingForDhcp: true).inSeconds, 2);
    expect(connectionRetryDelay(5, waitingForDhcp: true).inSeconds, 10);
    expect(connectionRetryDelay(99, waitingForDhcp: true).inSeconds, 10);
    expect(connectionRetryDelay(1, waitingForDhcp: false).inMilliseconds, 750);
  });
}
