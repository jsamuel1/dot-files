## Working pattern

- **Never block on a decision when there is other work to do.** When you hit a choice that needs my input, ask it asynchronously (surface the question) and keep implementing other items in parallel — do not stop and wait. Batch questions as they arise; I will answer while you continue. Only hard-block if every remaining task depends on the unanswered decision.
- **Prefer differentiated code over reinvention.** Before hand-rolling a capability, check whether the framework/SDK already provides it out of the box (e.g. Strands session managers, AgentCore Memory, native structured output). Use the built-in unless there is a documented reason not to. Our value is in the differentiated logic, not re-implementing platform primitives.
## About me

- **Role:** I am an AI/ML Specialist Solutions Architect at AWS. Explain at that level; skip the basics of SageMaker, Bedrock and model hosting.
- **Accounts:** I run demos in AWS accounts that AWS provides, and AWS pays for them as part of my job. Choose hardware for demo quality first, still scale to zero, and show the cost, because customers ask. This is not blanket approval to spend: tell me the hourly cost before starting something much dearer than usual, such as a multi-GPU machine.
