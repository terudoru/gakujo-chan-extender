import 'package:flutter/material.dart';

class GakujoLoadingIndicator extends StatelessWidget {
  const GakujoLoadingIndicator({super.key, this.label, this.value});

  final String? label;
  final double? value;

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator.adaptive(
        strokeWidth: 2,
        semanticsLabel: label,
        value: value,
      ),
    ),
  );
}
