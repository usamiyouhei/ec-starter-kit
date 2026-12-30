import React from "react";
import styles from "./page.module.scss";

export default function Home() {
  return (
    <main className={styles.main}>
      <p className={styles.label}>E-COMMERCE DEVELOPMENT</p>
      <h1>EC Starter Kit</h1>

      <p className={styles.description}>
        Reusable full-stack e-commerce platform.
      </p>
      <span>Development Phase 01</span>
    </main>
  );
}
