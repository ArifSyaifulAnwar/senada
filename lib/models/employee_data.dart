class EmployeeData {
  final int id;
  final String userId;
  final String nama;
  final String email;
  final String telepon;
  final String jabatan;
  final String departemen;
  final String status;
  final String tanggalBergabung;
  final String alamat;
  final String foto;
  final String nomorKaryawan;
  final String manager;
  final String? managerUserId;
  final List<String> skills;

  final String? gender;
  final String? additionalPhone;
  final String? citizenIdAddress;
  final String? residentialAddress;
  final String? postalCode;
  final String? jobs;
  final String? placeOfBirth;
  final String? birthDate;
  final String? maritalStatus;
  final String? bloodType;
  final String? religion;
  final String? nik;
  final String? nip;
  final String? npwp;
  final String? bpjsKetenagakerjaan;
  final String? passportNumber;
  final String? passportExpiry;

  final String? barcode;
  final String? branch;
  final String? companyName;
  final String? jobLevel;
  final String? employmentStatus;
  final String? endContractDate;
  final int? workingPeriodYear;
  final int? workingPeriodMonth;
  final int? workingPeriodDay;
  final String? bankName;
  final String? bankAccountNumber;
  final String? bankAccountName;
  final bool active;

  EmployeeData({
    required this.id,
    required this.userId,
    required this.nama,
    required this.email,
    required this.telepon,
    required this.jabatan,
    required this.departemen,
    required this.status,
    required this.tanggalBergabung,
    required this.alamat,
    required this.foto,
    required this.nomorKaryawan,
    required this.manager,
    this.managerUserId,
    required this.skills,
    this.gender,
    this.additionalPhone,
    this.citizenIdAddress,
    this.residentialAddress,
    this.postalCode,
    this.jobs,
    this.placeOfBirth,
    this.birthDate,
    this.maritalStatus,
    this.bloodType,
    this.religion,
    this.nik,
    this.nip,
    this.npwp,
    this.bpjsKetenagakerjaan,
    this.passportNumber,
    this.passportExpiry,
    this.barcode,
    this.branch,
    this.companyName,
    this.jobLevel,
    this.employmentStatus,
    this.endContractDate,
    this.workingPeriodYear,
    this.workingPeriodMonth,
    this.workingPeriodDay,
    this.bankName,
    this.bankAccountNumber,
    this.bankAccountName,
    this.active = true,
  });
}
