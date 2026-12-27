import 'package:flutter/material.dart';

class PaddedText extends StatelessWidget {
  final double vertical;
  final double horizontal;
  final TextStyle? style;
  final TextAlign? textAlign;
  final String data;

  const PaddedText(this.data,
      {this.vertical = 0.0, this.horizontal = 0.0, this.style, this.textAlign});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: horizontal, vertical: vertical),
      child: Text(
        data,
        style: style,
        textAlign: textAlign,
      ),
    );
  }
}
