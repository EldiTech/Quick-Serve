import 'package:integration_test/integration_test_driver.dart';

/// Runs an integration test and saves what it reports to
/// `build/perf/order_now_perf.json`.
Future<void> main() => integrationDriver(
      responseDataCallback: (data) => writeResponseData(
        data,
        testOutputFilename: 'order_now_perf',
        destinationDirectory: 'build/perf',
      ),
    );
