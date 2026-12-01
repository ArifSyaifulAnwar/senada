import 'package:excel/excel.dart' as ex;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:absensikaryawan/Screen admin/service/admin_attendance_service.dart';
import 'package:absensikaryawan/Services/multi_period_attendance_export.dart';

void main() {
  test('Rekap periode hanya berisi dua sheet data', () async {
    await initializeDateFormatting('id_ID');
    final period = HrdWorkPeriod(
      id: 1,
      tahun: 2026,
      bulan: 11,
      tanggalMulai: DateTime(2026, 11, 1),
      tanggalSelesai: DateTime(2026, 11, 30),
      keterangan: '',
    );
    final bytes = MultiPeriodAttendanceExport.build([
      EmployeePeriodRecap('123', 'Karyawan Contoh', 'HRD', [
        AttendancePeriodCount(period, 19, 18, 2, 0, 0, 1),
      ]),
    ]);

    expect(bytes, isNotNull);
    final workbook = ex.Excel.decodeBytes(bytes!);
    expect(
      workbook.sheets.keys,
      containsAll(['Rekap Karyawan', 'Per Periode']),
    );
    expect(workbook.sheets.keys, hasLength(2));
    expect(workbook.sheets.keys, isNot(contains('Sheet1')));
    expect(
      workbook['Rekap Karyawan']
          .cell(ex.CellIndex.indexByString('B5'))
          .value
          .toString(),
      contains('123'),
    );
    expect(
      workbook['Per Periode']
          .cell(ex.CellIndex.indexByString('B5'))
          .value
          .toString(),
      contains('Karyawan Contoh'),
    );
    expect(
      workbook['Rekap Karyawan']
          .cell(ex.CellIndex.indexByString('L5'))
          .value
          .toString(),
      contains('94.74'),
    );
    expect(
      workbook['Per Periode']
          .cell(ex.CellIndex.indexByString('M5'))
          .value
          .toString(),
      contains('94.74'),
    );
  });
}
