
import { StudyColors } from '../theme/StudyTheme';
import { getAIStorageContext } from '../services/AIStartupService';
import { readSpeechHotwords, saveSpeechHotwords } from '../services/SpeechHotwordStore';
import { normalizeSpeechHotwords, SpeechHotwordSettings } from '../services/SpeechHotwords';

@Component
export struct SpeechHotwordPanel {
  @Prop courseTitles: string[] = [];
  @State words: string[] = [];
  @State draft: string = '';
  @State search: string = '';
  @State selected: string[] = [];
  @State busy: boolean = true;
  @State showCourses: boolean = false;
  @State notice: string = '';
  private alive: boolean = true;

  aboutToAppear(): void { this.alive = true; this.load(); }
  aboutToDisappear(): void { this.alive = false; }

  private async load(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) { this.notice = '本地热词设置暂不可用，请重新打开'; return; }
    const settings: SpeechHotwordSettings = await readSpeechHotwords(getAIStorageContext(context));
    if (this.alive) {
      this.words = settings.words;
      this.selected = settings.courseWords;
      this.busy = false;
    }
  }

  private cleanDraft(): string { return this.draft.trim().replace(/\s+/g, ' '); }

  private draftError(): string {
    const word: string = this.cleanDraft();
    if (!word) return '请输入一个热词';
    if (normalizeSpeechHotwords([word]).length === 0) return '至少 2 个字符，可用中英文、数字及常见课程符号';
    if (this.words.some((value: string): boolean => value.toLowerCase() === word.toLowerCase())) return '这个热词已存在';
    return '';
  }

  private visibleWords(): string[] {
    return this.words.filter((word: string): boolean => word.toLowerCase().includes(this.search.trim().toLowerCase()));
  }

  private async save(words: string[], selected: string[]): Promise<boolean> {
    if (this.busy) return false;
    const context = this.getUIContext().getHostContext();
    if (context === undefined) { this.notice = '无法保存，请重新打开设置'; return false; }
    this.busy = true;
    this.notice = '';
    try {
      await saveSpeechHotwords(getAIStorageContext(context), { words: words, courseWords: selected });
      if (this.alive) { this.words = words; this.selected = selected; }
      return true;
    } catch {
      if (this.alive) this.notice = '保存失败，请重试';
      return false;
    } finally {
      if (this.alive) this.busy = false;
    }
  }

  private async submit(): Promise<void> {
    const error: string = this.draftError();
    if (error) { this.notice = error; return; }
    if (await this.save(this.words.concat([this.cleanDraft()]), this.selected) && this.alive) {
      this.draft = '';
      this.search = '';
    }
  }

  private async remove(word: string): Promise<void> {
    await this.save(this.words.filter((value: string): boolean => value !== word), this.selected);
  }

  @Builder
  private wordRow(word: string) {
    Row({ space: 10 }) {
      Text(word).fontSize(14).fontColor(StudyColors.ink).layoutWeight(1)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).accessibilityText(word)
      Button('删除', { type: ButtonType.Normal }).height(36).fontSize(12).borderRadius(10)
        .fontColor('#A64436').backgroundColor('#FAEBE1').enabled(!this.busy)
        .onClick(() => this.remove(word))
    }.width('100%').height(48).padding({ left: 12, right: 6 }).borderRadius(11).backgroundColor('#F4F6EF')
  }

  build() {
    Column({ space: 10 }) {
      Text('本地识别热词').fontSize(17).fontWeight(FontWeight.Bold).fontColor(StudyColors.ink)
      Text('添加常用词，方便在语音识别后选择替换。').fontSize(12).lineHeight(19).fontColor('#56675E')
      Row({ space: 8 }) {
        TextInput({ text: this.draft, placeholder: '添加热词' }).id('speech-hotwords-input')
          .layoutWeight(1).height(44).padding({ left: 12, right: 12 }).borderRadius(11)
          .fontSize(14).fontColor(StudyColors.ink).placeholderColor('#657166').backgroundColor('#F4F6EF')
          .enabled(!this.busy).onChange((value: string) => { this.draft = value; this.notice = ''; })
          .onSubmit(() => this.submit())
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.icon_plus')).width(20).height(20)
        }.id('speech-hotwords-save').width(44).height(44).borderRadius(12)
          .backgroundColor(StudyColors.lime).accessibilityText('添加热词')
          .enabled(!this.busy && this.cleanDraft().length > 0).onClick(() => this.submit())
      }.width('100%')
      if (this.notice.length > 0) {
        Text(this.notice).id('speech-hotwords-notice').fontSize(12).fontColor('#864530')
      }
      TextInput({ text: this.search, placeholder: '搜索热词' }).id('speech-hotwords-search')
        .width('100%').height(42).fontSize(13).backgroundColor('#F4F6EF').borderRadius(11)
        .fontColor(StudyColors.ink).placeholderColor('#657166')
        .onChange((value: string) => { this.search = value; })
      if (this.visibleWords().length > 0) {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.visibleWords(), (word: string) => { this.wordRow(word); }, (word: string): string => word)
          }.width('100%').padding({ right: this.visibleWords().length > 5 ? 8 : 0 })
        }.id('speech-hotwords-list').width('100%').height(Math.min(this.visibleWords().length, 5) * 56 - 8)
          .align(Alignment.Top).scrollBar(this.visibleWords().length > 5 ? BarState.On : BarState.Off)
          .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
      } else if (!this.busy) {
        Text(this.search.trim() ? '没有匹配的热词' : '暂无自定义热词').fontSize(12).fontColor(StudyColors.muted)
      }
      if (normalizeSpeechHotwords(this.courseTitles).length > 0) {
        Button((this.showCourses ? '收起' : '展开') + '课表课程名 · 已选 ' + this.selected.length.toString(),
          { type: ButtonType.Normal }).id('speech-hotwords-courses').width('100%').height(42).borderRadius(12)
          .fontSize(13).fontColor(StudyColors.forest).backgroundColor('#E9EDE2')
          .onClick(() => { this.showCourses = !this.showCourses; })
        if (this.showCourses) {
          Row({ space: 8 }) {
            Button('全选', { type: ButtonType.Normal }).id('speech-hotwords-all').layoutWeight(1)
              .height(40).borderRadius(11).fontSize(13).fontColor(StudyColors.forest).backgroundColor(StudyColors.lime)
              .enabled(!this.busy).onClick(() => this.save(this.words, normalizeSpeechHotwords(this.courseTitles)))
            Button('取消全选', { type: ButtonType.Normal }).id('speech-hotwords-none').layoutWeight(1)
              .height(40).borderRadius(11).fontSize(13).fontColor(StudyColors.forest).backgroundColor('#E9EDE2')
              .enabled(!this.busy).onClick(() => this.save(this.words, []))
          }.width('100%')
          Scroll() {
            Column({ space: 8 }) {
              ForEach(normalizeSpeechHotwords(this.courseTitles), (title: string) => {
                Button((this.selected.includes(title) ? '已选 · ' : '选用 · ') + title, { type: ButtonType.Normal })
                  .width('100%').height(48).borderRadius(11).fontSize(13).fontColor(StudyColors.forest)
                  .backgroundColor(this.selected.includes(title) ? StudyColors.lime : '#F4F6EF')
                  .enabled(!this.busy).onClick(() => this.save(this.words, this.selected.includes(title) ?
                    this.selected.filter((value: string): boolean => value !== title) : this.selected.concat([title])))
              }, (title: string): string => title)
            }.width('100%').padding({ right: normalizeSpeechHotwords(this.courseTitles).length > 5 ? 8 : 0 })
          }.width('100%').height(Math.min(normalizeSpeechHotwords(this.courseTitles).length, 5) * 56 - 8)
            .align(Alignment.Top).scrollBar(normalizeSpeechHotwords(this.courseTitles).length > 5 ? BarState.On : BarState.Off)
            .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
