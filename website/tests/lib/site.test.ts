import { footerLinks, headerLinks, pageTitle, themeColors, type Site } from "../../src/lib/site";
import { describe, expect, test } from "vitest";

const site: Site = { title: "Example", description: "An example app.", themeColor: "#ffffff" };
const repo = "git@github.com:example/app.git";
const links = [{ label: "Support", url: "https://example.com/support" }];

describe("pageTitle", () => {
  test("puts a page's own title before the site's", () => {
    expect(pageTitle({ ...site, appLayout: true, tagline: "Short" }, "Privacy Policy")).toBe("Privacy Policy · Example");
  });

  test("uses only the site title on a home page with nothing set", () => {
    expect(pageTitle(site)).toBe("Example");
    expect(pageTitle({ ...site, appLayout: null, tagline: null })).toBe("Example");
  });

  test("adds the description in the app layout and prefers a tagline", () => {
    expect(pageTitle({ ...site, appLayout: true })).toBe("Example: An example app.");
    expect(pageTitle({ ...site, appLayout: true, tagline: "Short" })).toBe("Example: Short");
    expect(pageTitle({ ...site, tagline: "Short" })).toBe("Example: Short");
  });
});

describe("themeColors", () => {
  test("uses one color for every scheme by default", () => {
    expect(themeColors(site)).toEqual([{ color: "#ffffff" }]);
    expect(themeColors({ ...site, themeColorDark: null })).toEqual([{ color: "#ffffff" }]);
  });

  test("splits light and dark when a dark color is set", () => {
    expect(themeColors({ ...site, themeColorDark: "#000000" })).toEqual([
      { color: "#ffffff", media: "(prefers-color-scheme: light)" },
      { color: "#000000", media: "(prefers-color-scheme: dark)" },
    ]);
  });
});

describe("headerLinks", () => {
  test("links the repository by default", () => {
    expect(headerLinks(site, repo)).toEqual([{ label: "GitHub", url: "https://github.com/example/app" }]);
  });

  test("is empty without a GitHub repository", () => {
    expect(headerLinks(site)).toEqual([]);
  });

  test("uses the configured links instead", () => {
    expect(headerLinks({ ...site, headerLinks: links }, repo)).toEqual(links);
  });
});

describe("footerLinks", () => {
  test("links the repository's pages and the privacy policy by default", () => {
    expect(footerLinks(site, repo)).toEqual([
      { label: "Source", url: "https://github.com/example/app" },
      { label: "Releases", url: "https://github.com/example/app/releases" },
      { label: "Issues", url: "https://github.com/example/app/issues" },
      { label: "Privacy", url: "/privacy" },
    ]);
  });

  test("keeps only the privacy policy without a GitHub repository", () => {
    expect(footerLinks(site, null)).toEqual([{ label: "Privacy", url: "/privacy" }]);
  });

  test("uses the configured links instead", () => {
    expect(footerLinks({ ...site, footerLinks: links }, repo)).toEqual(links);
  });
});
