class Employee {
    final String id;
    final String name;
    final String company;

    /// Work that can't be counted in pieces: a % is entered for the day.
    final bool calcat;

    Employee({
        required this.id,
        required this.name,
        required this.company,
        this.calcat = false,
    });

    factory Employee.fromJson(Map<String, dynamic> json) {
        return Employee(
            id: json['id'] as String,
            name: json['name'] as String,
            company: json['company'] ?? '',
            calcat: json['calcat'] == true || json['calcat'] == 1,
        );
    }
}