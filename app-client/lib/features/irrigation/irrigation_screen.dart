import 'package:flutter/material.dart';

class IrrigationScreen extends StatelessWidget {
  const IrrigationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Irrigation')),
      body: const Center(
        child: Text(
          'Sketch irrigation zones and maintain manual schedules for v1.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
