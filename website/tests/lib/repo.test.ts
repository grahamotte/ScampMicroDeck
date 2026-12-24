import { repoUrl } from "../../src/lib/repo";
import { describe, expect, test } from "vitest";

describe("repoUrl", () => {
  test("turns an SSH remote into the repository page", () => {
    expect(repoUrl("git@github.com:example/my.app.git")).toBe("https://github.com/example/my.app");
  });

  test("keeps an HTTPS remote's owner and name", () => {
    expect(repoUrl("https://github.com/example/app.git")).toBe("https://github.com/example/app");
    expect(repoUrl("https://github.com/example/app")).toBe("https://github.com/example/app");
  });

  test.each([undefined, null, "", "git@forge.test:example/app.git"])("has no page for %s", (repo) => {
    expect(repoUrl(repo)).toBeUndefined();
  });
});
