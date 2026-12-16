import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { router, window } from '@kit.ArkUI';
import { startDataInitialization, StartupResult } from '../services/StartupCoordinator';
import { loadLlmConfig } from '../services/LlmConfigService';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  // 服务卡片带来的目标页面：practice / module / review
  private pendingPage: string = '';

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    this.readWantPage(want);
    // P1-02：统一的启动数据屏障（恢复中断的恢复 → 迁移 → 续传作答 → 数据体检）。
    // 页面读取核心数据前会等待这个流程完成；失败时页面显示明确提示，不伪装成空数据。
    startDataInitialization(this.context).then((result: StartupResult) => {
      hilog.info(DOMAIN, 'testTag', 'startup data %{public}s: %{public}s',
        result.status, result.message);
    }).catch((err: Error) => {
      hilog.warn(DOMAIN, 'testTag', 'startup data pipeline failed %{public}s', err.message);
    });
    // AI 页面需要读取统一配置；这里提前加载一次，异常不影响应用启动
    loadLlmConfig(this.context).catch((err: Error) => {
      hilog.warn(DOMAIN, 'testTag', 'load llm config failed %{public}s', err.message);
    });
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onNewWant');
    this.readWantPage(want);
    this.routePendingPage();
  }

  /** 从 Want 中读取卡片跳转参数；没有参数时保持首页 */
  private readWantPage(want: Want): void {
    const params = want.parameters;
    if (params === undefined) {
      return;
    }
    const page = params['page'];
    if (typeof page === 'string' && (page as string).length > 0) {
      this.pendingPage = page as string;
    }
  }

  /** 卡片跳转：只允许三个白名单页面，避免外部随意拉起 */
  private routePendingPage(): void {
    if (this.pendingPage.length === 0) {
      return;
    }
    const page = this.pendingPage;
    this.pendingPage = '';
    let url = 'pages/Practice';
    if (page === 'module') {
      url = 'pages/ModulePractice';
    } else if (page === 'review') {
      url = 'pages/ReviewCenter';
    }
    setTimeout(() => {
      router.pushUrl({ url: url }).catch((err: Error) => {
        hilog.warn(DOMAIN, 'testTag', 'card route failed %{public}s', err.message);
      });
    }, 300);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      // 冷启动由卡片拉起：等首页挂载后再跳转
      this.routePendingPage();
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}