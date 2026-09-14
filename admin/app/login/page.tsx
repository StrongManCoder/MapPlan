"use client";

import { FormEvent, useState } from "react";
import { ArrowRight, LockKeyhole, MapPinned } from "lucide-react";
import { useRouter } from "next/navigation";

import { createSupabaseBrowserClient } from "@/lib/supabase-browser";

export default function LoginPage() {
  const router = useRouter();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [errorMessage, setErrorMessage] = useState("");
  const [isLoading, setIsLoading] = useState(false);

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setErrorMessage("");
    setIsLoading(true);

    try {
      const supabase = createSupabaseBrowserClient();
      const { error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) throw error;

      const response = await fetch("/api/auth/me", { cache: "no-store" });
      if (!response.ok) {
        await supabase.auth.signOut();
        throw new Error("该账号没有摄像头后台管理权限。");
      }
      router.replace("/dashboard");
      router.refresh();
    } catch (error) {
      setErrorMessage(error instanceof Error ? error.message : "登录失败，请稍后再试。");
    } finally {
      setIsLoading(false);
    }
  }

  return (
    <main className="auth-shell">
      <section className="auth-panel" aria-labelledby="login-title">
        <div className="brand-mark">
          <MapPinned size={22} aria-hidden="true" />
        </div>
        <p className="eyebrow">MapPlanPro / Camera Console</p>
        <h1 id="login-title">进入摄像头数据后台</h1>
        <p className="auth-copy">管理位置、状态和批量数据。地图端只读，所有正式修改在这里完成。</p>

        <form className="auth-form" onSubmit={handleSubmit}>
          <label htmlFor="email">邮箱</label>
          <input
            id="email"
            name="email"
            type="email"
            autoComplete="username"
            required
            value={email}
            onChange={(event) => setEmail(event.target.value)}
          />

          <label htmlFor="password">密码</label>
          <input
            id="password"
            name="password"
            type="password"
            autoComplete="current-password"
            required
            value={password}
            onChange={(event) => setPassword(event.target.value)}
          />

          {errorMessage ? (
            <p className="form-error" role="alert">
              <LockKeyhole size={16} aria-hidden="true" />
              {errorMessage}
            </p>
          ) : null}

          <button className="button button-primary button-wide" type="submit" disabled={isLoading}>
            {isLoading ? "正在验证..." : "登录后台"}
            <ArrowRight size={17} aria-hidden="true" />
          </button>
        </form>
      </section>
    </main>
  );
}
