import 'dart:convert';

import 'package:flutter/material.dart';

import 'facility_detail.dart';

class FacilityRecordsScreen extends StatefulWidget {
  const FacilityRecordsScreen({super.key});

  @override
  State<FacilityRecordsScreen> createState() => _FacilityRecordsScreenState();
}

class _FacilityRecordsScreenState extends State<FacilityRecordsScreen> {
  late Future<List<Map<String, dynamic>>> _records;
  String? _prefecture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _records = _readRecords(DefaultAssetBundle.of(context));
  }

  Future<List<Map<String, dynamic>>> _readRecords(AssetBundle bundle) async {
    final data = await bundle.loadString('assets/external-candidates.ndjson');
    return const LineSplitter()
        .convert(data)
        .where((line) => line.trim().isNotEmpty)
        .map((line) => jsonDecode(line) as Map<String, dynamic>)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('自販機の設置資料')),
      body: SafeArea(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _records,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('設置資料を読み込めませんでした'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final all = snapshot.requireData;
            final regions =
                all
                    .map((row) => row['prefecture'])
                    .whereType<String>()
                    .toSet()
                    .toList()
                  ..sort();
            final rows = _prefecture == null
                ? all
                : all.where((row) => row['prefecture'] == _prefecture).toList();
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButton<String>(
                    hint: const Text('全国'),
                    isExpanded: true,
                    value: _prefecture,
                    items: [
                      const DropdownMenuItem(value: null, child: Text('全国')),
                      for (final name in regions)
                        DropdownMenuItem(value: name, child: Text(name)),
                    ],
                    onChanged: (name) => setState(() => _prefecture = name),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    key: ValueKey(_prefecture),
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      return ListTile(
                        leading: Icon(
                          row['A'] == true
                              ? Icons.local_drink_outlined
                              : Icons.apartment_outlined,
                        ),
                        title: Text(placeName(row)),
                        subtitle: Text(
                          '${facilityListLocation(row)}　${placeLabel(row)}',
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FacilityDetail(row),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
