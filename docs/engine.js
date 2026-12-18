// Pure, DOM-free rule generator & diagnostic report parser shared by docs/app.js and Swift JSC parity tests.
(function (root) {
  function getCatalog(catalog) {
    return catalog || root.MAC_OVERSEAS_RULES;
  }

  function sanitizeProxyGroup(raw) {
    const cleaned = String(raw || "").trim().replace(/[\r\n,#'"]/g, "");
    return cleaned || "PROXY";
  }

  function collectSections(scenarios, catalog) {
    const cat = getCatalog(catalog);
    const active = new Set(scenarios && scenarios.length ? scenarios : [
      "apple_intelligence", "chatgpt_extension", "apple_news",
      "intl_maps", "spotlight_weather", "private_relay", "media_suite", "dev_and_safety"
    ]);
    const matched = [];
    for (const sec of cat.sections) {
      if (sec.scenarios.some((id) => active.has(id))) {
        matched.push(sec);
      }
    }
    const needsAIProcs = active.has("apple_intelligence") || active.has("chatgpt_extension");
    return { matched, needsAIProcs, cat };
  }

  function formatRuleLines(sec, group) {
    return sec.rules.map((r) => `${r.type},${r.value},${r.policy || group}`);
  }

  /**
   * client: "clash_yaml" | "clash_script" | "surge_sgmodule" | "router"
   */
  function generateProxyRules(client, scenarios, proxyGroup, catalog) {
    const group = sanitizeProxyGroup(proxyGroup);
    const { matched, needsAIProcs, cat } = collectSections(scenarios, catalog);
    const out = [];

    if (client === "clash_yaml") {
      out.push("# Mac解锁助手 · Clash Verge Rev / Mihomo 覆写规则（可直接粘贴到「全局扩展覆写配置 / Merge」）");
      out.push(`# 1. 重要：请务必把下面所有 ${group} 替换为你订阅中真实存在的海外策略组名（不存在会导致配置加载失败）`);
      out.push("# 2. prepend-rules 会自动插在所有 DIRECT / Apple-CN / 17.0.0.0/8 / GEOIP,CN 之前；开启 TUN + udp: true，关闭 Apple MITM");
      out.push("prepend-rules:");
      for (const sec of matched) {
        out.push(`  # ${sec.title}`);
        for (const line of formatRuleLines(sec, group)) {
          out.push(`  - '${line}'`);
        }
      }
      if (needsAIProcs) {
        out.push("  # 系统 AI 守护进程（防直连 17.0.0.0/8）");
        for (const proc of cat.aiProcesses) {
          out.push(`  - 'PROCESS-NAME,${proc},${group}'`);
        }
        out.push("");
        out.push("# 如开启 fake-ip 且 Siri/PCC 超时，可取消下方 dns.fake-ip-filter 注释（Mihomo 使用 '+.' 前缀）：");
        out.push("# dns:");
        out.push("#   fake-ip-filter:");
        for (const f of cat.mihomoFakeIPFilter) {
          out.push(`#     - '${f}'`);
        }
      }
      return out.join("\n");
    }

    if (client === "clash_script") {
      const ruleStrings = [];
      for (const sec of matched) {
        for (const line of formatRuleLines(sec, group)) {
          ruleStrings.push(line);
        }
      }
      if (needsAIProcs) {
        for (const proc of cat.aiProcesses) {
          ruleStrings.push(`PROCESS-NAME,${proc},${group}`);
        }
      }
      out.push("// Mac解锁助手 · Clash Verge Rev 全局扩展脚本（直接粘贴到「全局扩展脚本」）");
      out.push("function main(config) {");
      out.push("  const extraRules = [");
      for (const line of ruleStrings) {
        out.push(`    ${JSON.stringify(line)},`);
      }
      out.push("  ];");
      out.push("  config.rules = [...extraRules, ...(config.rules || [])];");
      if (needsAIProcs) {
        out.push("  // 如 Siri / PCC 在 fake-ip 下超时，取消下方注释以放行真实 DNS 解析：");
        out.push("  // config.dns = config.dns || {};");
        out.push("  // const extraFilter = " + JSON.stringify(cat.mihomoFakeIPFilter) + ";");
        out.push("  // config.dns['fake-ip-filter'] = [...new Set([...(config.dns['fake-ip-filter'] || []), ...extraFilter])];");
      }
      out.push("  return config;");
      out.push("}");
      return out.join("\n");
    }

    if (client === "surge_sgmodule") {
      out.push("#!name=Mac解锁助手（Apple 外区生态置顶分流）");
      out.push("#!desc=适用于 Surge for Mac / Shadowrocket 模块。Surge 请只开「增强模式」，关闭「设为系统代理」，并确保关闭 Apple MITM。");
      out.push("");
      out.push("[Rule]");
      for (const sec of matched) {
        out.push(`# ${sec.title}`);
        for (const line of formatRuleLines(sec, group)) {
          out.push(line);
        }
      }
      if (needsAIProcs) {
        out.push("# 系统 AI 守护进程（防直连 17.0.0.0/8）");
        for (const proc of cat.aiProcesses) {
          out.push(`PROCESS-NAME,${proc},${group}`);
        }
      }
      return out.join("\n");
    }

    // router
    out.push("# Mac解锁助手 · 软路由 / 旁路由透明网关规则片段（OpenClash / ShellCrash / PassWall）");
    out.push("# 放到所有直连与 Apple-CN 规则之前，确认旁路由已放行 UDP 443（QUIC / OHTTP）");
    for (const sec of matched) {
      out.push(`# ${sec.title}`);
      for (const line of formatRuleLines(sec, group)) {
        out.push(line);
      }
    }
    return out.join("\n");
  }

  /**
   * Parse a pasted sanitized diagnostic report from MacOverseas or MacGPS into structured findings.
   */
  function analyzeSanitizedReport(text) {
    const raw = String(text || "").trim();
    if (!raw) return null;
    const issues = [];
    const ok = [];

    const regionMatch = raw.match(/国行机型[（(]([A-Z/]+)[)）]|CH\/A/);
    const spoofedMatch = raw.match(/RegionSpoof\.kext=(?:true|present)/i);
    if (regionMatch && !spoofedMatch) {
      issues.push({ level: "blocker", title: "国行 CH/A 设备硬件区码未伪装", fix: "仅解锁 Apple 智能 / 新 Siri 时需要用 enableMacosAI 伪装 LL/A；解锁 Apple News / 国际地图完全无需关 SIP。" });
    } else if (spoofedMatch) {
      ok.push("已检测到 RegionSpoof.kext（区码伪装层已就绪）");
    }

    if (/AMFI_Bypass=true|amfi_get_out_of_my_way=1/i.test(raw)) {
      issues.push({ level: "blocker", title: "nvram boot-args 含 amfi_get_out_of_my_way=1", fix: "这会直接破坏 Apple Intelligence 私有云证明（PCC），移除该参数并重启 Mac。" });
    }

    if (/MITM=detected/i.test(raw)) {
      issues.push({ level: "blocker", title: "检测到 Apple 域名 HTTPS MITM 解密拦截", fix: "彻底关闭代理里旧版 wloc 残留的 Apple MITM 解密，否则 PCC 证书固定必失败。" });
    }

    const pepMatch = raw.match(/Apple pep\/gcc:\s*(unavailable|CN|[A-Z]{2})\b/i);
    if (pepMatch) {
      const cc = pepMatch[1].toUpperCase();
      if (cc === "CN" || cc === "UNAVAILABLE") {
        issues.push({ level: "blocker", title: `Apple 出口检测（pep/gcc）=${cc}`, fix: "把 ls.apple.com 置顶到海外节点，并开启 TUN / 增强模式。" });
      } else {
        ok.push(`Apple 出口正常（${cc}）`);
      }
    }

    if (/仅系统 HTTP\/SOCKS 代理/.test(raw)) {
      issues.push({ level: "blocker", title: "当前仅开启了系统代理（未开 TUN / 增强模式）", fix: "地图后台 geod、Siri 与 PCC 守护进程不走普通 HTTP 系统代理，请打开代理软件的 TUN / 增强模式。" });
    } else if (/已开 TUN \+ 系统代理双开/.test(raw)) {
      issues.push({ level: "warn", title: "同时开启了 TUN 与系统代理双开", fix: "若使用 Surge，请只开「增强模式」并关闭「设为系统代理」。" });
    } else if (/已开启 TUN/.test(raw)) {
      ok.push("代理已开启 TUN / 增强模式");
    }

    const combinedMatch = raw.match(/combined=([^\n]*?)(?:,\s*wifi=|$)/i);
    if (combinedMatch) {
      const combVal = combinedMatch[1].trim();
      if (/\bCN\b/i.test(combVal)) {
        issues.push({ level: "blocker", title: "countryd 综合国家码仍包含 CN", fix: "在 Mac解锁助手（或 MacGPS）选海外城市并保持「海外地区同步」开启，点击应用位置 + 重启 Mac。" });
      } else if (combVal && !/^none$/i.test(combVal)) {
        ok.push("countryd 国家码已为海外");
      }
    }

    if (/HAS_LINWOOD=2|linwoodAvailability=0/i.test(raw)) {
      issues.push({ level: "info", title: "新版 LLM Siri 灰度门（HAS_LINWOOD）尚未向当前环境开放", fix: "这是 Apple 服务端/系统版本灰度门控，与代理或 MacGPS 无关；基础 Apple Intelligence（写作工具/图乐园/照片消除）不受此门影响。" });
    }

    if (/PCC=(?:FAIL|BLOCKED|TIMEOUT)|PCC Relay[^:]*:\s*(?:FAIL|BLOCKED|TIMEOUT)/i.test(raw)) {
      issues.push({ level: "blocker", title: "Apple Intelligence PCC 中继不可达", fix: "导入下方规则并开启节点 UDP 转发；不要疯狂连点重试以免触发 32001 限流。" });
    }
    if (/Siri=(?:FAIL|BLOCKED|TIMEOUT)/i.test(raw)) {
      issues.push({ level: "blocker", title: "Siri 后端（guzzoni.apple.com）不可达", fix: "确认代理已开 TUN / 增强模式并将 guzzoni.apple.com 及 assistantd/Siri 进程置顶走海外节点。" });
    }
    if (/IntlMaps=(?:FAIL|BLOCKED|TIMEOUT)/i.test(raw)) {
      issues.push({ level: "warn", title: "国际版苹果地图服务器不可达", fix: "确认代理已开 TUN / 增强模式并将 *.ls.apple.com 置顶到海外节点。" });
    }
    if (/ChatGPT=(?:FAIL|BLOCKED|TIMEOUT|403)|ChatGPT[^:]*:\s*(?:FAIL|BLOCKED|TIMEOUT)/i.test(raw)) {
      issues.push({ level: "warn", title: "OpenAI / ChatGPT 扩展接口受限或超时", fix: "将 openai.com / chatgpt.com 与 SiriPreferenceExtension 指向美/日/新等支持节点（避开香港/大陆）。" });
    }
    if (/PrivateRelay=(?:FAIL|BLOCKED|TIMEOUT)/i.test(raw)) {
      issues.push({ level: "warn", title: "iCloud+ 私密代理中继不可达", fix: "在代理规则放行 mask-api.icloud.com、mask.icloud.com 及 *.apple-dns.net。" });
    }
    if (/IPv6Leak=true/i.test(raw)) {
      issues.push({ level: "warn", title: "检测到 IPv6 直连可能绕过代理", fix: "在代理软件中启用 IPv6 接管或在系统网络设置将 IPv6 设为「仅限本地链路」。" });
    }
    if (/Apple Model CDN.*slow_proxied|Apple Model CDN.*误走慢速代理/i.test(raw)) {
      issues.push({ level: "warn", title: "Apple 模型下载 CDN（updates.cdn-apple.com）疑似误走慢速海外代理", fix: "容易导致 Apple 智能模型下载卡在 13%！请在代理规则顶部加入 DOMAIN-SUFFIX,cdn-apple.com,DIRECT，并在 Mihomo dns.fake-ip-filter 追加 +.cdn-apple.com（资格与 Siri/PCC 仍走外区代理）。" });
    }
    const cleanMatch = raw.match(/Proxy Cleanliness:\s*(\d+)\/100/i);
    if (cleanMatch) {
      const score = parseInt(cleanMatch[1], 10);
      if (score < 40) {
        issues.push({ level: "blocker", title: `网络纯净度偏低（${score}/100）`, fix: "当前出口 IP 风险分过高或地区受限，易触发 AI 拒服与人机验证，建议切换低风险美/日/新原生或住宅线路。" });
      } else if (score < 60) {
        issues.push({ level: "warn", title: `网络纯净度一般（${score}/100）`, fix: "若遇 ChatGPT 报错或频繁弹窗验证，可切换更纯净的线路并确认出口一致。" });
      } else {
        ok.push(`网络纯净度良好（${score}/100）`);
      }
    }

    return { issues, ok };
  }

  root.MacOverseasEngine = {
    generateProxyRules,
    analyzeSanitizedReport,
    sanitizeProxyGroup,
  };
})(typeof globalThis !== "undefined" ? globalThis : this);
