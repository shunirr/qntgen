module swift_unicode_strings {
  type Label = { text: str }
  type Caption = Plain(str) | Labeled(Label)

  var plain: str
  var label: Label
  var caption: Caption
  var plainEqual: bool
  var recordEqual: bool
  var variantEqual: bool

  action init = all {
    plain' = "é",
    label' = { text: "é" },
    caption' = Plain("é"),
    plainEqual' = true,
    recordEqual' = true,
    variantEqual' = true,
  }

  action inspect = all {
    plain' = plain,
    label' = label,
    caption' = caption,
    plainEqual' = plain == "é",
    recordEqual' = label == { text: "é" },
    variantEqual' = caption == Plain("é"),
  }

  action step = any { inspect }
}
