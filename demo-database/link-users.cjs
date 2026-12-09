
const {
    initializeApp,
    applicationDefault
} = require("firebase-admin/app");

const {
    getAuth
} = require("firebase-admin/auth");

const {
    getFirestore,
    FieldValue
} = require("firebase-admin/firestore");

const app = initializeApp({
    credential: applicationDefault(),
    projectId: "doodhflow",
});

const db = getFirestore(app);
const auth = getAuth(app);



// Usage:
//   node link-users.cjs            dry run for the 3 demo accounts
//   node link-users.cjs --apply    link the 3 demo accounts
//   node link-users.cjs --email someone@example.com --user-id customer_002 \
//        --role customer [--business-id <id>] [--apply]
// The users/{user-id} document must already exist with the same role.
// For milkmen and customers, user-id is their milkmen/ or customers/ id.

function arg(name) {
    const i = process.argv.indexOf(name);
    return i >= 0 ? process.argv[i + 1] : undefined;
}

// --business-id <id> for dairies created from the app's sign-up screen
// (see the owner's businesses/ document id). Defaults to the original dairy.
const businessId = arg("--business-id") || "demo_business_001";

const demoAccounts = [
    {
        email: "owner@doodhflow.example",
        userId: "demo_owner",
        role: "owner",
    },
    {
        email: "milkman@doodhflow.example",
        userId: "milkman_1",
        role: "milkman",
    },
    {
        email: "customer@doodhflow.example",
        userId: "customer_001",
        role: "customer",
    },
];

const single = arg("--email");

if (single && !(arg("--user-id") && ["owner", "milkman", "customer"].includes(arg("--role")))) {
    console.error("--email needs --user-id and --role owner|milkman|customer");
    process.exit(1);
}

const accounts = single
    ? [{ email: single, userId: arg("--user-id"), role: arg("--role") }]
    : demoAccounts;

async function linkUsers() {
    const businessRef = db
        .collection("businesses")
        .doc(businessId);

    const business = await businessRef.get();

    if (!business.exists ||
        business.data().isDemo !== true) {
        throw new Error("Demo business verification failed.");
    }

    const batch = db.batch();

    for (const account of accounts) {
        const user = await auth.getUserByEmail(account.email);

        const ref = businessRef
            .collection("users")
            .doc(account.userId);

        const existing = await ref.get();
        const data = existing.data();

        if (!existing.exists ||
            data.isDemo !== true ||
            data.role !== account.role ||
            data.status !== "active" ||
            user.disabled) {
            throw new Error(
                "Invalid demo user: " + account.userId
            );
        }

        // A customer login is linked only to a completed customer whose
        // mobile is valid and used by no other customer (imported
        // customers may still be incomplete or share a number).
        if (account.role === "customer") {
            const customer = await businessRef
                .collection("customers")
                .doc(account.userId)
                .get();
            const phone = String(customer.data()?.phone || "").trim();

            if (!customer.exists ||
                customer.data().status !== "active" ||
                !/^[6-9][0-9]{9}$/.test(phone)) {
                throw new Error(
                    "Customer " + account.userId +
                    " is not active with a valid mobile number."
                );
            }

            const samePhone = await businessRef
                .collection("customers")
                .where("phone", "==", phone)
                .get();

            if (samePhone.size > 1) {
                throw new Error(
                    "Mobile of customer " + account.userId +
                    " is used by another customer."
                );
            }
        }

        if (data.authLinked &&
            data.authUid !== user.uid) {
            throw new Error(
                "User already linked to another UID."
            );
        }

        batch.update(ref, {
            authUid: user.uid,
            email: account.email,
            authLinked: true,
            updatedAt: FieldValue.serverTimestamp(),
        });

        // Index the Firebase Auth UID so security rules and the app can
        // find this login's user record without hardcoded IDs.
        batch.set(businessRef.collection("members").doc(user.uid), {
            businessId,
            userId: account.userId,
            role: account.role,
            status: "active",
            updatedAt: FieldValue.serverTimestamp(),
        });

        // Which dairy this login belongs to (read by the app at sign-in).
        batch.set(db.collection("userBusinesses").doc(user.uid), {
            businessId,
        });

        console.log("Validated: " + account.role);
        console.log("UID: " + user.uid);
    }

    if (!process.argv.includes("--apply")) {
        console.log("Dry run passed. No changes made.");
        return;
    }

    await batch.commit();

    console.log("Linked " + accounts.length + " account(s) successfully.");
}

linkUsers().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
});
