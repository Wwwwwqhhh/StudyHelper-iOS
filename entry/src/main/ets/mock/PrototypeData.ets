

import { DemoCourse, DemoMessage, DemoTask } from '../models/StudyModels';

export function createDemoCourses(): DemoCourse[] {
  return [
    {
      id: 'course-1',
      title: '数据库原理',
      location: '第 6 教学楼 · 302',
      start: '08:00',
      end: '09:35',
      day: 0,
      category: '专业课',
      color: '#E8EEDB'
    },
    {
      id: 'course-2',
      title: '交互设计基础',
      location: '第 3 教学楼 · 205',
      start: '14:00',
      end: '15:35',
      day: 0,
      category: '设计课',
      color: '#F2E5D6'
    },
    {
      id: 'course-3',
      title: '计算机网络',
      location: '第 6 教学楼 · 401',
      start: '10:00',
      end: '11:35',
      day: 1,
      category: '专业课',
      color: '#E0EAE7'
    },
    {
      id: 'course-4',
      title: '移动应用开发',
      location: '实验楼 · 208',
      start: '14:00',
      end: '15:35',
      day: 2,
      category: '实验课',
      color: '#E8EEDB'
    },
    {
      id: 'course-5',
      title: '大学英语',
      location: '第 2 教学楼 · 108',
      start: '08:00',
      end: '09:35',
      day: 3,
      category: '公共课',
      color: '#F2E5D6'
    }
  ];
}

export function createDemoTasks(): DemoTask[] {
  return [
    {
      id: 'task-1',
      title: '完成 ER 图设计',
      course: '数据库原理',
      deadline: '10月21日 · 周三 18:00',
      done: false
    },
    {
      id: 'task-2',
      title: '整理学习助手页面草图',
      course: '交互设计基础',
      deadline: '10月23日 · 周五 20:00',
      done: false
    },
    {
      id: 'task-3',
      title: '阅读网络协议第一章',
      course: '计算机网络',
      deadline: '10月19日 · 周一 12:00',
      done: true
    }
  ];
}

export function createDemoMessages(): DemoMessage[] {
  return [
    {
      id: 1,
      role: 'assistant',
      text: '你好，我是课间学伴。\n把课程、作业和想法交给我，我们一步一步整理。\n\n现在是界面原型模式，试试下面的示例吧。'
    }
  ];
}
