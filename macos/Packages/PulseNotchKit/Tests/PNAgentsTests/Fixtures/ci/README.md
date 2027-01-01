# CI fixtures (AGENTS.md §11.2)

Output of `gh run list --branch <b> --limit 5 --json databaseId,status,conclusion,headBranch,name,workflowName,url,createdAt,updatedAt,headSha`.
The field shapes were checked against real `gh` output from public repositories on 31 Dec 2026
(conclusion is `""` until a run completes). Values are sanitized/constructed: repo `example/app`,
branch `feature/login`, the push happens at 2026-12-31T09:30:00Z.
