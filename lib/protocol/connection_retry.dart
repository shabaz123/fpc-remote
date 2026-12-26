// Five retries after the first attempt. Automatic reconnection is independent
// of this startup limit and applies after the display has actually connected.
const initialConnectionAttempts = 6;

bool shouldRetryConnection({
  required bool wanted,
  required bool hasConnected,
  required bool autoReconnect,
  required int failures,
}) => wanted && (hasConnected ? autoReconnect : failures < initialConnectionAttempts);

Duration connectionRetryDelay(int failures, {required bool waitingForDhcp}) {
  final delays = waitingForDhcp
      ? const [2000, 4000, 6000, 8000, 10000]
      : const [750, 1500, 3000, 5000, 5000];
  return Duration(milliseconds: delays[(failures - 1).clamp(0, delays.length - 1).toInt()]);
}
