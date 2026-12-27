import 'package:flutter/material.dart';

class LabelWidget extends StatelessWidget {
  final String value;
  final String label;
  final Color color;

  LabelWidget(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              label,
              style: TextStyle(fontSize: 15),
            ),
          ),
          flex: 5,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(value,
                style: TextStyle(
                    fontSize: 16,
                    color: color,
                    fontWeight: FontWeight.w700)),
          ),
          flex: 5,
        )
      ],
    );
  }
}
