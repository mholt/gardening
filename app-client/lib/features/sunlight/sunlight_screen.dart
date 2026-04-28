import 'package:flutter/material.dart';

class SunlightScreen extends StatelessWidget {
  const SunlightScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sunlight')),
      body: const Center(
        child: Text(
          'Computed sunlight exposure bands will be shown here for drawn areas.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
