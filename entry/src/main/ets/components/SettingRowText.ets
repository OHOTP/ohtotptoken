@ComponentV2
export struct SettingRowText {
  @Require @Param title: ResourceStr;
  @Param description: ResourceStr = '';
  @Param descriptionColor: ResourceColor = $r('sys.color.ohos_id_color_text_secondary');
  @Param descriptionMaxLines: number = 0;
  @Param selected: boolean = false;

  build() {
    Column({ space: 2 }) {
      Text(this.title)
        .fontSize($r('sys.float.ohos_id_text_size_body1'))
        .fontColor(this.selected ? $r('sys.color.interactive_active') : $r('sys.color.ohos_id_color_text_primary'))
        .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
      if (this.description !== '') {
        Text(this.description)
          .fontSize($r('sys.float.ohos_id_text_size_body2'))
          .fontColor(this.descriptionColor)
          .maxLines(this.descriptionMaxLines > 0 ? this.descriptionMaxLines : undefined)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }
}
