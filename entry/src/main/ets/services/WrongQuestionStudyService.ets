
export class WrongQuestionStudyService {
  answered: boolean = false;
  answerOpen: boolean = false;
  lastAnswerOpen: boolean = false;
  notesOpen: boolean = false;
  private peekAllowed: boolean = false;
  reset(): void { this.answered=false; this.answerOpen=false; this.lastAnswerOpen=false;this.notesOpen=false; this.peekAllowed=false; }
  requestAnswer(): string {
    if (this.answerOpen) { this.answerOpen=false; return 'changed'; }
    if (!this.answered && !this.peekAllowed) return 'confirm';
    this.answerOpen=true; return 'changed';
  }
  requestLastAnswer(): string {
    if(this.lastAnswerOpen){this.lastAnswerOpen=false;return 'changed';}
    if(!this.answered&&!this.peekAllowed)return 'confirm';
    this.lastAnswerOpen=true;return 'changed';
  }
  confirmPeek(target: string='answer'): void { this.peekAllowed=true;if(target==='lastAnswer')this.lastAnswerOpen=true;else this.answerOpen=true; }
  toggleNotes(): void { this.notesOpen=!this.notesOpen; }
  acceptSubmission(): void { this.answered=true; this.answerOpen=true; }
}
