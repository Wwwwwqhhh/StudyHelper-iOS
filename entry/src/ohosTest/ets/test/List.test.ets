import abilityTest from './Ability.test';
import nativeAIHttpTest from './NativeAIHttp.test';
import nativeStudyAgentTest from './NativeStudyAgent.test';

export default function testsuite() {
  abilityTest();
  nativeAIHttpTest();
  nativeStudyAgentTest();
}
