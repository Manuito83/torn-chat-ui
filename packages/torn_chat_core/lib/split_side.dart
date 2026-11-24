enum SplitSide {
  left,
  right;

  SplitSide get other => this == left ? right : left;
}
