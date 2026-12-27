
import { StudyColors } from '../theme/StudyTheme';
import { DemoCourse } from '../models/StudyModels';
import { StudyBadge } from './StudyBadge';

@Component
export struct CourseCard {
  @Prop course: DemoCourse;
  onOpen: (course: DemoCourse) => void = (course: DemoCourse) => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Column({ space: 5 }) {
          Text(this.course.start)
            .fontFamily('serif')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(StudyColors.ink)
          Text(this.course.end)
            .fontSize(10)
            .fontColor(StudyColors.muted)
        }
        .width(54)
        .alignItems(HorizontalAlign.Start)
        Column()
          .width(3)
          .height(39)
          .backgroundColor(this.course.color === '#F2E5D6' ? StudyColors.orange : StudyColors.forest)
          .borderRadius(2)
        Column({ space: 6 }) {
          Text(this.course.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(StudyColors.ink)
          Text((this.course.sectionsText ? this.course.sectionsText + ' · ' : '') + this.course.location)
            .fontSize(10)
            .fontColor(StudyColors.muted)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        StudyBadge({ label: this.course.category, fillColor: this.course.color })
      }
      .width('100%')
      .padding(15)
    }
    .width('100%')
    .backgroundColor(StudyColors.surface)
    .border({ width: 1, color: StudyColors.line })
    .borderRadius(16)
    .margin({ bottom: 10 })
    .accessibilityText(this.course.title + '，' + this.course.start + '，点击查看课程详情')
    .onClick(() => this.onOpen(this.course))
  }
}
